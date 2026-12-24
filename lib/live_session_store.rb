require "json"
require "securerandom"
require "thread"
require "digest"
require "zlib"
require "base64"
require_relative "game_participants"
require_relative "network_errors"
require_relative "game_session_clock"
require_relative "table_control"
require_relative "game_statistics_identity"
require_relative "game_room_presence_identity"
require_relative "game_room_background"
require_relative "game_event_protocol"
require_relative "game_session_contracts"
require_relative "live_session_content"
require_relative "server_random"
require_relative "private_cards"

# The authoritative, ephemeral state of one Game Room table lives in one
# discoverable LiveSession.  Every mutation is appended to the session stack;
# repositories only project that ordered log into their familiar row-shaped
# values.  App tables are deliberately not involved in room or game state.
require_relative 'tournament_marker'

class GameRoomLiveSessionStore
  ResourceConflict = Class.new(GameRoomNetworkErrors::GamePaused)
  class StartRosterChanged < ArgumentError
    attr_reader :missing

    def initialize(missing)
      @missing = missing
      super("The table roles changed before the game started")
    end
  end
  StartOwnerChanged = Class.new(ArgumentError)
  KIND = "elten_game_room_table".freeze
  PROTOCOL = GameRoomEventProtocol::NATIVE_PACKET_VERSION
  FEATURE_DISCOVERY_PROTOCOL = 3
  LIFECYCLE_DISCOVERY_PROTOCOL = 4
  NAMED_SEATS_DISCOVERY_PROTOCOL = 5
  THINKING_TIME_DISCOVERY_PROTOCOL = 6
  CURRENT_DISCOVERY_PROTOCOL = 7
  SERVER_RANDOM_DISCOVERY_PROTOCOL = 8
  PRIVATE_CARDS_DISCOVERY_PROTOCOL = 9
  CONTENT_DISCOVERY_PROTOCOL = 10
  DISCOVERY_BYTES = 1024
  MAX_OPTIONS_BYTES = 8192
  MAX_CAPACITY = GameRoomTableControl::MAX_SEATS
  STACK_ENTRIES = 4_096
  STACK_ENTRY_BYTES = 16_384
  ARCHIVE_EVENTS_PER_RECORD = 10
  MAX_ARCHIVE_EVENTS = (STACK_ENTRIES - 8) * ARCHIVE_EVENTS_PER_RECORD
  STACK_PAGE_SIZE = 128
  EVENT_ID_MULTIPLIER = 100
  DISCOVERY_LIMIT = 100
  INVITATION_TTL = 5 * 60

  # A widget and a screen can attach separate readers to the same native
  # membership. Remember only its integer cursor, never the history or a
  # strong reference to the SDK session. A later visit gets a different key.
  VISIT_CURSORS = ObjectSpace::WeakMap.new
  VISIT_CURSORS_LOCK = Mutex.new
  private_constant :VISIT_CURSORS, :VISIT_CURSORS_LOCK

  Record = Struct.new(
    :table_id,
    :sequence,
    :message_id,
    :sender,
    :packet,
    :created_at,
    :estimated_time,
    :server_random,
    :server_pool,
    keyword_init: true
  )

  def initialize(program, changed: nil, endpoint_provider: nil, presence_changed: nil, clock: GameRoomClock, local_view: false)
    @program = program
    @clock, @local_view = clock, local_view
    @changed = changed
    @presence_changed = presence_changed
    @endpoint_provider = endpoint_provider || -> { @program.live_sessions }
    @endpoint = nil
    @invitation_endpoint = nil
    @rooms = {}
    @sessions = {}
    @native_session_ids = {}
    @discovered = {}
    @pending_invitations = {}
    @resolved_invitations = {}
    @mutex = Mutex.new
    @callback_dispatch_mutex = Mutex.new
    @published_discovery = {}
    @discovery_retry_at = {}
    @inactive_rooms = {}
    @discovery_due, @activity_publish_at, @realtime_activity = {}, {}, {}
    @discovery_work_lock = Mutex.new
    runtime = Programs.current_runtime if defined?(Programs) && Programs.respond_to?(:current_runtime)
    if @local_view
      initialize_local_work(runtime)
    else
      @discovery_work = GameRoomBackground::Work.new(runtime: runtime)
      @program.class.manage(@discovery_work) if @program.class.respond_to?(:manage)
    end
  end

  # Własność zaczyna się przed initialize: runtime może przejąć Work i rzucić.
  def initialize_local_work(runtime)
    @discovery_work = GameRoomBackground::Work.allocate
    complete = false
    primary = nil
    begin
      @discovery_work.send(:initialize, runtime: runtime)
      @program.class.manage(@discovery_work) if @program.class.respond_to?(:manage)
      complete = true
    rescue Exception => error
      primary = error
      raise error, cause: error.cause
    ensure
      unless complete
        begin
          close_local_view
        ensure
          raise primary, cause: primary.cause if primary
        end
      end
    end
  end
  private :initialize_local_work

  # Jawny lifecycle odłączonego widoku. Nie wywołuje close pokoju/native SDK.
  def close_local_view
    raise ArgumentError, 'Nie jest to lokalny widok transakcji' unless @local_view
    @mutex.synchronize { @local_view_closed = true }
    primary = nil
    begin
      @discovery_work.close
    rescue Exception => error
      primary = error
      raise error, cause: error.cause
    ensure
      begin
        @program.class.release(@discovery_work) if @program.class.respond_to?(:release)
      ensure
        @mutex.synchronize do
          @endpoint = @invitation_endpoint = nil
          @sessions.clear
          @discovery_due.clear
          @changed = @presence_changed = nil
        end
        raise primary, cause: primary.cause if primary
      end
    end
    nil
  end

  def start
    @clock.synchronize
    current = endpoint
    current.sessions.to_a.each { |session| attach_supported_session(session) } if current.respond_to?(:sessions)
    true
  end

  def local_actor
    return nil unless @local_view
    current = endpoint
    current.local_session_actor if current.is_a?(GameRoomSessionContracts::LocalActor)
  end

  # Workers must observe queued moves even while the app scene is covered,
  # including before committing a plan. Visible UI delivery belongs to ELTEN.
  # Never reconnect, poll the server or tick other programs here.
  def dispatch_pending_events
    return 0 unless @callback_dispatch_mutex.try_lock

    begin
      current = @mutex.synchronize { @endpoint }
      return 0 unless current && current.respond_to?(:dispatch_events)
      return 0 if current.closed?

      # The host also bounds this call to 10 ms and guards native reentrancy.
      current.dispatch_events(32)
    ensure
      @callback_dispatch_mutex.unlock
      dispatch_discovery_publication
    end
  end

  def maintain_pending_work
    dispatch_discovery_publication
    nil
  end

  # Private live messages never enter the public stack or replay. Consumers
  # still validate the sender, game/round and commitment at the game layer.
  def send_private_game(table_id:, session_id:, recipient:, payload:, message_id:)
    session = active_session(table_id)
    raise IOError, "The private game connection is unavailable" unless session&.respond_to?(:send_private)
    raise ArgumentError, "Invalid private game payload" unless payload.is_a?(Hash) && JSON.generate(payload).bytesize <= 2048
    session.send_private(recipient, {"type" => "game_room_private", "version" => 1,
      "session_id" => session_id.to_i, "payload" => payload}, message_id: message_id, timeout: 5)
  end

  def private_game_messages_pending?(table_id, session_id)
    @mutex.synchronize { (@rooms[table_id]&.private_game_messages || []).any? { |item| item[:session_id] == session_id.to_i } }
  end

  def take_private_game_messages(table_id, session_id)
    @mutex.synchronize { @rooms[table_id]&.take_private_game_messages(session_id.to_i) || [] }
  end

  # Replaceable public presentation only, never a stack entry or an accepted
  # move. Callers send from a worker and validate game/turn/author on receipt.
  def send_game_preview(table_id:, session_id:, payload:, message_id:)
    session = active_session(table_id)
    raise IOError, "The preview connection is unavailable" unless session && !session.closed?
    raise ArgumentError, "Invalid preview payload" unless payload.is_a?(Hash) && JSON.generate(payload).bytesize <= 2048
    session.send({"type" => "game_room_preview", "version" => 1,
      "session_id" => session_id.to_i, "payload" => payload}, message_id: message_id, retries: 0)
  end

  def take_game_previews(table_id, session_id)
    @mutex.synchronize { @rooms[table_id]&.take_public_game_previews(session_id.to_i) || [] }
  end

  def create_room(name:, game:, owner:, game_options:, capacity: MAX_CAPACITY, private_table: false, resume_save_id: nil, bot_count: 0, bot_names: nil, tournament_match: nil, stack_entries: STACK_ENTRIES, creation_guard: nil)
    unless stack_entries.is_a?(Integer) && stack_entries.between?(STACK_ENTRIES, 32_768)
      raise ArgumentError, "Invalid session history capacity"
    end
    start
    account = invitation_account_identity
    raise GameRoomNetworkErrors::GamePaused, 'Room creation account changed' unless same_user?(account.last, owner)
    table_id = unused_identifier
    maximum = bounded_capacity(capacity)
    offline = @local_view && endpoint.respond_to?(:offline?) && endpoint.offline?
    metadata = {
      "kind" => KIND,
      # Shared thinking-time rules require the same replay rules on all clients.
      # Earlier clients must not join and silently ignore a clock/timeout event.
      # The explicit offline transaction view has no server RNG. Its existing
      # recorded local inputs must not be labelled as server-authenticated draws.
      "protocol" => offline || GameRoomServerRandom.actions(game).empty? ? CURRENT_DISCOVERY_PROTOCOL : SERVER_RANDOM_DISCOVERY_PROTOCOL,
      "table_id" => table_id,
      "statistics_room_id" => GameRoomPresence::Identity.create,
      "owner" => owner.to_s,
      "name" => name.to_s,
      "game" => game.to_s,
      "game_options" => game_options.to_s,
      "private" => private_table == true,
      "resume_save_id" => resume_save_id.to_s,
      "created_at" => @clock.now.to_i
    }
    metadata['tournament_match'] = GameRoomTournamentMarker.copy(tournament_match) if tournament_match
    if tournament_match && GameRoomPrivateCards.supported?(game)
      raise ArgumentError, 'Tournament private hands do not support bots or saved games' if bot_count.to_i.positive? || !resume_save_id.to_s.empty?
      metadata['protocol'] = PRIVATE_CARDS_DISCOVERY_PROTOCOL
      metadata['private_cards'] = GameRoomPrivateCards::VERSION
    end
    metadata = content_metadata(metadata)
    count = [[bot_count.to_i, 0].max, maximum - 1].min
    discovery = metadata.merge("status" => "waiting", "bot_count" => count,
      "player_count" => 1 + count, "max_players" => maximum)
    wire_discovery = compact_discovery(discovery)
    packet = GameRoomEventProtocol.record_packet(kind: 'room_created', actor: owner,
      data: metadata.slice('name', 'game', 'owner', 'game_options', 'created_at', 'tournament_match').merge(
        'status' => 'waiting', 'max_players' => maximum, 'bot_count' => count,
        'bot_names' => Array.new(count) { |index| bot_names.to_a[index] }))
    creation_guard&.call
    raise GameRoomNetworkErrors::GamePaused, 'Room creation account changed' unless invitation_account_current?(account)
    session = account.first.create(
      metadata: metadata,
      participant_metadata: participant_metadata(table_id),
      capacity: maximum,
      visibility: private_table == true ? :private : :public,
      discovery_metadata: wire_discovery,
      stack_entry_bytes: STACK_ENTRY_BYTES,
      stack_entries: stack_entries,
      pool_count: metadata['private_cards'] ? GameRoomPrivateCards::MAX_POOLS : 1,
      private_messages: true
    )
    raise GameRoomNetworkErrors::GamePaused, 'Room creation account changed' unless invitation_account_current?(account)
    if stack_entries > STACK_ENTRIES && session.limits.fetch("max_stack_entries", 0).to_i < stack_entries
      raise ArgumentError, "Requested session history capacity was not granted"
    end
    attach_session(table_id, session)
    append_packet(table_id, packet)
    table_for(table_id)
  rescue Exception => error
    raise unless @local_view || error.is_a?(StandardError)
    begin
      session&.close
    rescue StandardError
      nil
    ensure
      # Lokalny cleanup nie zastępuje własnego primary, również przez throw.
      raise error, cause: error.cause if @local_view
    end
    raise
  end

  def discover_rooms(game: nil, include_private: false)
    start
    source = endpoint
    found = {}
    discovered = {}
    discover_pages(source: source, sources: include_private ? [:created, :invited, :public] : [:public]).each do |item|
      metadata = item.discovery_metadata
      next if !supported_metadata?(metadata)

      table_id = positive_identifier(metadata["table_id"])
      next if table_id == nil

      begin
        row = table_from_discovered(item, metadata)
      rescue ArgumentError, Zlib::Error, JSON::ParserError
        next # One malformed public description must not hide all other rooms.
      end
      discovered[table_id] = item
      row = table_for(table_id, fallback: row) if active_session(table_id) != nil
      next if row == nil || (game != nil && row["game"].to_s != game.to_s)
      next if row["private"] == true && !include_private

      found[table_id] = row
    end
    replace_discovered_cache(discovered, source)
    active_table_ids.each do |table_id|
      row = table_for(table_id)
      next if row == nil || (game != nil && row["game"].to_s != game.to_s)
      next if row["private"] == true && !include_private

      found[table_id] = row
    end
    # Membership can enrich a local row with the voice join secret. Discovery
    # consumers never need that member-scoped data, even for our current room.
    verify_discovery_source!(source)
    found.values.map { |row|row.reject { |key,_|key=='voice' } }
      .select { |row| %w[waiting playing].include?(row["status"].to_s) }
      .sort_by { |row| [row["status"].to_s == "waiting" ? 0 : 1, -row["updated_at"].to_i, -row["__id"].to_i] }
  end

  def current_room(user)
    account = invitation_account_identity
    return nil unless same_user?(account.last, user)

    start
    memberships = account.first.sessions.to_a
    username = user.to_s
    selected = active_table_ids.filter_map do |table_id|
      native = active_session(table_id)
      next unless native && memberships.any? { |session| session.equal?(native) }
      next if !connected_users(table_id).any? { |candidate| same_user?(candidate, username) }

      row = table_for(table_id)
      [row, native] if row
    end.max_by { |row, _native| [row["created_at"].to_i, row["__id"].to_i] }
    return nil unless selected && invitation_account_current?(account)

    room, native = selected
    active_session(table_identifier(room)).equal?(native) ? room : nil
  end

  def room_snapshot(table_or_id, force: false, read_only: false, **read_options)
    table_id = table_identifier(table_or_id)
    return nil if table_id == nil
    expected = native_resource_id(table_or_id)
    return nil if expected && active_session(table_id)&.id.to_s != expected

    ensure_current(table_id, force: force, **read_options)
    session = active_session(table_id)
    return nil if session == nil || (expected && session.id.to_s != expected)

    reconcile_control_owner(table_id) unless read_only
    table = table_for(table_id)
    return nil if table == nil || !%w[waiting playing].include?(table["status"].to_s)

    members = connected_users(table_id)
    owner = table["owner"].to_s
    members.sort_by! { |member| same_user?(member, owner) ? 0 : 1 }
    publish_discovery(table_id) unless read_only
    GameRoomSessionContracts::RoomSnapshot.new(
      table: table,
      members: unique_users(members),
      bots: room_bots(table_id, table),
      observers: observer_users(table_id, members: members)
    ).to_h
  end

  def set_observer(table_or_id, observing, actor:, subject: nil)
    table_id = table_identifier(table_or_id)
    raise ArgumentError, "Invalid room" if table_id == nil
    raise ArgumentError, "Only your own table role may be changed" if !same_user?(endpoint.user, actor)

    ensure_current(table_id, force: true)
    members = connected_users(table_id)
    raise GameRoomNetworkErrors::RoleChangeUnavailable, :not_member if !members.any? { |member| same_user?(member, actor) }
    target = subject || actor
    raise ArgumentError, "Invalid role subject" unless target.is_a?(String) && target.length.between?(1, 64) && GameRoomParticipants.human?(target)
    raise GameRoomNetworkErrors::RoleChangeUnavailable, :not_owner if subject && !same_user?(actor, owner_for(table_id))
    raise GameRoomNetworkErrors::RoleChangeUnavailable, :not_member unless members.any? { |member| same_user?(member, target) }
    data = { "role" => observing ? "observer" : "player" }
    data["subject"] = subject if subject

    append_record(
      table_id,
      "room_role",
      data,
      actor: actor
    )
    observer_users(table_id, members: members)
  end

  def join_room(table, user, &admission)
    table_id = table_identifier(table)
    return :closed if table_id == nil
    account = invitation_account_identity
    return :closed unless same_user?(account.last, user)
    expected = native_resource_id(table)
    existing = active_session(table_id)
    return :closed if existing && expected && existing.id.to_s != expected
    verify_room_resource!(table_id, expected) if expected
    # Another endpoint for the same account owns a different native visit.
    # The local SDK collection is authoritative here and does not perform I/O.
    if existing && account.first.sessions.to_a.any? { |session| session.equal?(existing) }
      return :already_here if connected_users(table_id).any? { |name| same_user?(name, user) } && invitation_account_current?(account)
    end

    # DiscoveredSession#join creates membership on the endpoint that found it.
    # A widget/notification may pass a row discovered by another program
    # instance. Resolve through this store, whose callback queue the game owns.
    return :closed unless endpoint.equal?(account.first)
    discovered = @mutex.synchronize { @discovered[table_id] if @endpoint.equal?(account.first) }
    discovered = nil if discovered && expected && discovered.id.to_s != expected
    discovered ||= discover_item(table_id, native_id: expected, source: account.first)
    return :closed if discovered == nil
    verify_room_resource!(table_id, discovered.id.to_s)
    grant = GameRoomInvitationIdentity.grant(table["__discovered_session"]) if table.is_a?(Hash) && table["private"] == true
    # Refresh only at the explicit join boundary, not while navigating a list.
    # A cached full table may have gained a free place since it was displayed.
    if discovered.respond_to?(:refresh) && discovered.respond_to?(:limits) && discovered.limits.to_h["discovery_refresh"] == true
      discovered.refresh(timeout: 10)
    end
    return :closed if grant && grant != GameRoomInvitationIdentity.grant(discovered)
    return :closed if discovered.respond_to?(:state) && discovered.state.to_s == "closed"
    return :full if discovered.respond_to?(:can_join?) && !discovered.can_join? && discovered.join_reason.to_s == "full"
    return :closed unless invitation_account_current?(account)

    session = discovered.join(participant_metadata: participant_metadata(table_id))
    status = admit_joined_session(table_id, session, account: account, &admission)
    resolve_discovered_invitation(table_id, session, account: account) if [:joined, :full].include?(status)
    status
  end

  def update_room(table_or_id, changes, actor:)
    table_id = table_identifier(table_or_id)
    raise ArgumentError, "Invalid room" if table_id == nil

    allowed = %w[status bot_count bot_names bot_players game_options updated_at]
    values = changes.to_h.each_with_object({}) do |(key, value), result|
      name = key.to_s
      result[name] = value if allowed.include?(name)
    end
    values["updated_at"] = @clock.now.to_i
    append_record(table_id, "room_state", values, actor: actor)
    publish_discovery(table_id)
    table_for(table_id)
  end

  # Called from the existing network/snapshot path, never from a native UI
  # callback. A room change updates its public description, not its identity.
  # Failed publication must not turn an already committed game action into a
  # failed action. Retain the old fingerprint so the next sync can retry.
  def publish_discovery(table_id, expected_session: nil)
    begin_room_io(table_id)
    session = active_session(table_id)
    return false unless session&.owner? && session.respond_to?(:update_discovery_metadata)
    return false if expected_session && !session.equal?(expected_session)
    lock = @mutex.synchronize { room_state(table_id).control_lock ||= Mutex.new }
    unless lock.try_lock
      queue_discovery_publication(table_id, delay: 1)
      return false
    end
    begin
      return false unless active_session(table_id).equal?(session) && session.owner?
      row = table_for(table_id)
      return false unless row
      metadata = session.metadata.to_h.merge(control_metadata(session)).merge(
        "owner" => row["owner"], "name" => row["name"], "game" => row["game"],
        "game_options" => row["game_options"], "status" => row["status"],
        "bot_count" => row["bot_count"], "player_count" => row["player_count"],
        "max_players" => row["max_players"])
      previous = session.discovery_metadata.to_h['last_activity_at'].to_i
      activity = row['last_activity_at'].to_i
      deadline = @mutex.synchronize { @activity_publish_at.fetch(table_id, 0) }
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      if activity > previous && now < deadline
        queue_discovery_publication(table_id, delay: deadline - now)
        activity = previous
      end
      metadata['last_activity_at'] = activity if activity.positive?
      metadata['roster'] = discovery_roster(table_id, session, row)
      metadata.delete('roster') unless metadata['roster']
      return false if @published_discovery[table_id] == metadata
      if now < @discovery_retry_at.fetch(table_id, 0)
        queue_discovery_publication(table_id, delay: @discovery_retry_at[table_id] - now)
        return false
      end
      session.update_discovery_metadata(compact_discovery(metadata), timeout: 5)
      @mutex.synchronize { @activity_publish_at[table_id] = now + 60 } if activity > previous
      @published_discovery[table_id] = metadata
      @discovery_retry_at.delete(table_id)
      true
    rescue StandardError => error
      @discovery_retry_at[table_id] = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
      queue_discovery_publication(table_id, delay: 5)
      log_warning("discovery publication", table_id, error)
      false
    ensure
      lock.unlock
    end
  ensure
    end_room_io(table_id)
  end

  # Server ownership is the only source of current rights. The stack ledger
  # records their history; neither the creator nor an arbitrary stack writer
  # can confer these rights by declaring themselves the new master.
  def transfer_room_owner(table_or_id, user, control_guard: nil)
    id = table_identifier(table_or_id)
    native = active_session(id)
    raise ArgumentError, "Only the table master may transfer the table" unless native&.owner?
    target = native.participants.find { |participant| same_user?(participant.user, user) }
    raise ArgumentError, "The user is not at this table" unless target
    return true if same_user?(native.owner.user, user)
    control_guard&.call
    begin
      native.transfer_ownership(target)
    rescue StandardError => error
      # A native owner-changed event may have confirmed the mutation before
      # its HTTP reply failed. Never resend a transfer speculatively.
      dispatch_pending_events
      raise error unless same_user?(native.owner&.user, user)
    end
    raise GameRoomNetworkErrors::UncertainWrite, "Table master transfer is not confirmed" unless same_user?(native.owner&.user, user)
    emit_change(id, :table, nil)
    true
  end

  def reconcile_control_owner(table_or_id)
    id = table_identifier(table_or_id)
    native = active_session(id)
    return false unless native&.owner? && native.respond_to?(:update_discovery_metadata)
    ledger = control_ledger(id)
    return false unless ledger.complete
    return false if same_user?(ledger.current_owner, native.owner.user)
    !!publish_control(id, nil, {}, owner_handoff: true)
  end

  def set_seat_controller(table_or_id, session_id:, seat:, bot:, control_guard: nil)
    raise ArgumentError, 'Choose the replacement participant' unless bot
    replace_game_player(table_or_id, session_id: session_id, player: seat, control_guard: control_guard)
  end

  # A nil target creates a named bot; a spectator replaces the selected
  # occupant. Everything is one anchored
  # record, so a reader never observes two participants in the same place.
  def replace_game_player(table_or_id, session_id:, player:, replacement: nil, control_guard: nil)
    id = table_identifier(table_or_id)
    native = active_session(id)
    raise ArgumentError, "Only the table master may replace a player" unless native&.owner?
    ledger = control_ledger(id)
    raise GameRoomNetworkErrors::GamePaused, "Table master synchronization is pending" unless ledger.complete && same_user?(ledger.current_owner, native.owner.user)
    game = game_session(session_id, table: id)
    raise GameRoomNetworkErrors::GamePaused, 'Players cannot be replaced in a game with private hands' if game && GameRoomPrivateCards.enabled?(game)
    raise GameRoomNetworkErrors::GamePaused, "The player is not in this game" unless game && GameRoomParticipants.includes?(game['__players'], player)
    raise GameRoomNetworkErrors::GamePaused, 'The game is being saved' if game['__frozen']
    publish_control(id, session_id, {}, replacement: [player, replacement], control_guard: control_guard) != false
  end

  def publish_control(table_id, session_id, controllers, checkpoint_from: nil, players: nil, replacement: nil, control_guard: nil, owner_handoff: false)
    begin_room_io(table_id)
    lock = @mutex.synchronize { room_state(table_id).control_lock ||= Mutex.new }
    lock.synchronize do
      native = active_session(table_id)
      return false if owner_handoff && !native&.owner?
      raise ArgumentError, "Only the table master may update controllers" unless native&.owner?
      ledger = control_ledger(table_id)
      if owner_handoff
        # Another reader may have confirmed this owner and installed a
        # substitute while we waited. Never publish its predecessor's roster.
        return false unless ledger.complete && !same_user?(ledger.current_owner, native.owner.user)
        start = latest_game_start_record(table_id)&.packet&.fetch('data')
        session_id = start&.fetch('session_id')
        initial = start&.fetch('players').to_a
        players = ledger.players(session_id, initial: initial) unless initial.empty?
      end
      raise GameRoomNetworkErrors::GamePaused, "Incomplete control history" unless ledger.complete
      if replacement
        control_guard&.call
        latest = latest_game_start_record(table_id)
        raise GameRoomNetworkErrors::GamePaused, 'The game has changed' unless latest && latest.packet.dig('data', 'session_id') == session_id.to_i
        current = game_session(session_id, table: table_id)
        raise GameRoomNetworkErrors::GamePaused, 'The game is being saved' if current['__frozen']
        players = current.fetch('__players').dup
        source, target = replacement
        index = players.index { |person| same_user?(person, source) }
        raise GameRoomNetworkErrors::GamePaused, 'The player is not in this game' unless index
        if target == nil
          raise GameRoomNetworkErrors::GamePaused, 'This place already has a computer' if GameRoomParticipants.bot?(source)
          occupied = (players + connected_users(table_id)).map { |person| GameRoomParticipants.display_name(person) }
          names = GameRoomBotNames.pick(occupied: occupied)
          all_players = current.fetch('__initial_players', []) + current.fetch('__seat_changes', []).flat_map { |change| change['players'] }
          number = (all_players + players).map { |person| GameRoomParticipants.bot_number(person).to_i }.max.to_i + 1
          target = GameRoomParticipants.bot_id(table_id, number, name_token: names)
        else
          # Revalidate after the selection dialog, under the control lock.
          # A stale choice must not exchange two occupied places.
          raise GameRoomNetworkErrors::GamePaused, 'The replacement is already playing' if GameRoomParticipants.includes?(players, target)
          target = connected_users(table_id).find { |person| same_user?(person, target) }
          raise GameRoomNetworkErrors::GamePaused, 'The user is not at this table' unless target && GameRoomParticipants.human?(target)
        end
        players[index] = target
      end
      # A control change must be anchored with its actual server position, not
      # a guessed next position (another participant can append concurrently).
      data = {"previous" => checkpoint_from ? nil : ledger.anchor, "owner" => native.owner.user,
        "session_id" => session_id.to_i, "controllers" => controllers, "from" => checkpoint_from || 0}
      data['players'] = players if players
      record = append_record(table_id, GameRoomTableControl::KIND, data, actor: endpoint.user)
      # The stack orders remote actions and this candidate. Recheck its exact
      # prior prefix before authenticating the new roster. Failure leaves an
      # inert, unanchored record, just like an unconfirmed metadata write.
      control_guard&.call(record.sequence) if replacement
      anchor = GameRoomTableControl.anchor(record)
      metadata = native.discovery_metadata.to_h.merge(GameRoomTableControl::ANCHOR_KEY => anchor)
      begin
        native.update_discovery_metadata(compact_discovery(metadata), timeout: 5)
      rescue StandardError => error
        dispatch_pending_events
        raise error unless control_metadata(native)[GameRoomTableControl::ANCHOR_KEY] == anchor
      end
      @published_discovery.delete(table_id)
      emit_change(table_id, :table, nil)
      anchor
    end
  ensure
    end_room_io(table_id)
  end

  def deactivate_room(table_or_id, deferred: false, expected_guest: nil, owner_guard: nil)
    table_id = table_identifier(table_or_id)
    return false if table_id == nil

    session, attachment, connection = @mutex.synchronize { [@sessions[table_id], @rooms[table_id]&.attachment, @endpoint] }
    return false if session == nil
    return false if owner_guard && (deferred || expected_guest)
    if expected_guest
      return false unless expected_guest.equal?(attachment) && !session.owner? && native_resource_id(table_or_id) == session.id.to_s &&
        @endpoint_provider.call.equal?(connection) && connection.sessions.any? { |candidate| candidate.equal?(session) }
    end

    begin_room_io(table_id)
    io_started = true
    if deferred
      # Rejected provisional joins have no table screen to retain. Preserve
      # the SDK's deferred cleanup, without reporting a successful UI exit.
      !expected_guest && session.owner? ? session.close : session.leave
    else
      return false unless confirmed_native_departure(session, guest_only: !!expected_guest, &owner_guard)
    end
    removed = @mutex.synchronize do
      # The native RPC may return after a new endpoint has joined this room.
      # Its close callback has the same identity guard; the caller must not
      # erase a newer attachment (or its pending write) after that callback.
      room = @rooms[table_id]
      next false unless room && room.attachment.equal?(attachment)
      current = @sessions[table_id]
      next false if current && !current.equal?(session)
      room.finish_visit
      @native_session_ids.delete_if { |_native_id, id| id == table_id }
      @sessions.delete(table_id)
      retain_inactive_room(table_id)
      true
    end
    emit_presence_change if removed
    raise GameRoomNetworkErrors::GamePaused, 'The table membership changed while leaving' unless removed
    true
  ensure
    end_room_io(table_id) if io_started
  end

  def connected_users(table_or_id)
    table_id = table_identifier(table_or_id)
    session = table_id == nil ? nil : active_session(table_id)
    return [] if session == nil

    unique_users(session.participants.to_a.map { |participant| participant.user.to_s })
  end

  # Local membership state only: this must not discover, join or read the
  # server. A table window can be reopened after leaving the same native room.
  def active_membership?(table_or_id)
    table_id = table_identifier(table_or_id)
    table_id != nil && active_session(table_id) != nil
  end

  # A UI intention belongs to this visit, not just the same room ID after
  # leaving and rejoining. Reading the attachment never discovers/reconnects.
  def membership_token(table_or_id)
    table_id = table_identifier(table_or_id)
    native = table_id && active_session(table_id)
    return unless native
    @mutex.synchronize { @rooms[table_id]&.attachment if @sessions[table_id].equal?(native) }
  end

  # Unlike the final owner's name, this local token also records A -> B -> A.
  # It scopes queued roster input without invalidating unrelated chat drafts.
  def ownership_token(table_or_id)
    table_id = table_identifier(table_or_id)
    native = table_id && active_session(table_id)
    return unless native
    @mutex.synchronize { @rooms[table_id]&.ownership_token if @sessions[table_id].equal?(native) }
  end

  # Cached native capabilities only. The requested capacity at create time is
  # not necessarily the server's grant; this never opens or refreshes a room.
  def game_action_limits(table_or_id)
    table_id = table_identifier(table_or_id)
    session = table_id && @mutex.synchronize { @sessions[table_id] }
    session && !session.closed? ? session.limits.slice('max_stack_entry_bytes', 'max_stack_entries').dup : {}
  end

  # Used only after a definite capacity refusal. Neither accessor starts
  # synchronization: these are the SDK's locally confirmed quota and trim.
  def game_history_space(table_or_id)
    native = active_session(table_identifier(table_or_id))
    return unless native
    state, limit = native.stack_state, native.limits['max_stack_entries']
    return unless limit && state.key?('count') && state.key?('trimmed_through')
    {capacity: limit, trimmed: state['trimmed_through'], free: limit - state['count']}
  end

  def append_activity(table:, kind:, actor:, message: "", subject: nil, invitation_id: nil,
    message_id: nil, expected_session_id: nil, expected_membership: nil)
    table_id = table_identifier(table)
    raise ArgumentError, "Invalid activity room" if table_id == nil

    if kind.to_s == 'chat' && expected_session_id != nil
      write_guard = lambda do |native|
        next false unless expected_membership && native && !native.closed? && same_user?(actor, endpoint.user)
        # Reuse the authenticated projection. An arbitrary participant may
        # append an invalid game_started packet, but cannot change this guard's
        # match identity. Validation is local and may not run under @mutex.
        records = records_for(table_id, read_only: true)
        anchor = control_metadata(native)[GameRoomTableControl::ANCHOR_KEY]
        @mutex.synchronize do
          room = @rooms[table_id]
          cache = room&.validated_records
          next false unless cache && cache[:records].equal?(records) && cache[:source].equal?(room.records) &&
            cache[:key] == [room.record_generation, native, anchor]
          current = cache.fetch(:game_starts).last
          @sessions[table_id].equal?(native) && room&.attachment.equal?(expected_membership) &&
            current&.packet&.dig('data', 'session_id').to_i == expected_session_id.to_i
        end
      end
      return unless write_guard.call(active_session(table_id))
    end

    data = {
      "activity_kind" => kind.to_s,
      "message" => message.to_s,
      "owner" => table["owner"].to_s,
      "game" => table["game"].to_s
    }
    if %w[created joined].include?(kind.to_s)
      native = active_session(table_id)
      member = native&.participants.to_a.find { |person| same_user?(person.user, actor) }
      data['visit'] = member.id.to_s if member
      write_guard = ->(current) { current.equal?(native) && current && !current.closed? }
    end
    if %w[invited invitation_rejected].include?(kind.to_s)
      data.merge!("subject" => subject.to_s, "invitation_id" => invitation_id.to_i)
      # A lost HTTP reply must not duplicate a confirmed invitation activity.
      identity = [table["__live_session_id"], actor.to_s.downcase, subject.to_s.downcase, invitation_id, kind]
      hex = Digest::SHA256.hexdigest(JSON.generate(identity))[0, 32]
      hex[12] = "5"
      hex[16] = "8"
      message_id = [hex[0, 8], hex[8, 4], hex[12, 4], hex[16, 4], hex[20, 12]].join("-")
    end
    record = append_record(table_id, "room_activity", data, actor: actor, message_id: message_id, write_guard: write_guard)
    activity_record(record)
  end

  # One confirmed stack record changes the options and supplies its history.
  # The caller also replays the last match: a room status alone is not proof
  # that it ended. Never replace the room, its participants or its visibility.
  def change_game_options(table:, options:, expected_options:, expected_session_id:)
    table_id = table_identifier(table)
    ensure_current(table_id, force: true)
    current = table_for(table_id)
    latest = find_game_session(table_id)
    return false unless current && same_user?(endpoint.user, current["owner"])
    return false if GameRoomTournamentMarker.present?(current, latest)
    return false unless latest.to_h["__id"].to_i == expected_session_id.to_i
    return true if current["game_options"].to_s == options.to_s
    return false unless current["game_options"].to_s == expected_options.to_s
    return false if latest && latest["__frozen"] && !latest["__aborted"]
    return false if latest == nil && !current["resume_save_id"].to_s.empty?
    record = append_record(table_id, "room_state", {
      "game_options" => options.to_s, "options_changed" => true,
      "expected_options" => expected_options.to_s, "expected_session_id" => expected_session_id.to_i,
      "updated_at" => @clock.now.to_i
    }, actor: endpoint.user)
    _projection, applied = project_room_records(table_id, {})
    record != nil && applied.include?(record.sequence)
  end

  def abort_game(session, reason: nil)
    raise ArgumentError, 'Invalid interruption reason' unless reason.nil? || GameRoomEventProtocol.valid_interruption_reason?(reason,session['game'])
    table_id = table_identifier(session["table_id"])
    id = session["__id"].to_i
    ensure_current(table_id, force: true)
    return false unless same_user?(endpoint.user, owner_for(table_id))
    latest = find_game_session(table_id)
    return false unless latest.to_h["__id"].to_i == id
    return true if game_aborted?(table_id, id)
    return false if game_frozen?(table_id, id)

    hex = Digest::SHA256.hexdigest("abort:#{active_session(table_id).id}:#{id}")[0, 32]
    hex[12], hex[16] = "5", "8"
    uuid = [hex[0, 8], hex[8, 4], hex[12, 4], hex[16, 4], hex[20, 12]].join("-")
    data = {"session_id" => id, "frozen" => true, "aborted" => true}
    data['reason'] = reason if reason
    append_record(table_id, "game_boundary", data, actor: endpoint.user, message_id: uuid)
    true
  end

  def start_game(table:, game:, players:, options:, actor:, restore: nil, requested_session_id: nil)
    table_id = table_identifier(table)
    raise ArgumentError, "Invalid room" if table_id == nil
    statistics, archive, archive_id, chunks = preflight_game_start(table_id, actor, restore)
    state = table_for(table_id)
    requested_players = unique_users(players.to_a)
    membership = active_session(table_id)
    validate_start_owner!(table_id, membership, actor)
    private_cards = validate_private_start!(table_id, requested_players, restore)
    validate_start_roster!(table_id, state, requested_players)

    if requested_session_id
      unless requested_session_id.is_a?(Integer) && requested_session_id.between?(1,2_000_000_000) && game_sessions(table_id).empty?
        raise ArgumentError, 'A pre-bound game must be the first game on a new table'
      end
    end
    game_session_id = requested_session_id || unused_game_identifier(table_id)
    # Persist and verify any local secrets before uploading an archive or
    # making the restored game visible to other clients.
    restore[:before_publish]&.call(game_session_id) if restore != nil
    # Keep one complete room-state record before the new game. The immutable
    # room identity remains in native session metadata. No current-game replay
    # is truncated, and chat already received by this client stays local.
    through = @mutex.synchronize { @rooms[table_id]&.stack_cursor.to_i }
    checkpoint_state = state.slice("status", "bot_count", "bot_names", "bot_players", "game_options", "updated_at", "voice")
    checkpoint_state["observers"] = observer_users(table_id)
    checkpoint = append_record(table_id, "room_state", checkpoint_state, actor: actor)
    # A role or another update can land just before this checkpoint. It is
    # not part of our snapshot: keep that prefix until a later clean start.
    compact = checkpoint && checkpoint.sequence == through + 1
    if restore != nil
      # A retried import may leave orphan archive chunks, but no published
      # game. Retain this complete room checkpoint before uploading again.
      trim_previous_games(table_id, through) if compact && game_sessions(table_id).empty?
      chunks.each_with_index do |events, index|
        append_record(table_id, "game_archive", { "archive_id" => archive_id, "index" => index, "events" => events }, actor: actor)
      end
    end
    payload = {
      "session_id" => game_session_id,
      "game" => game.to_s,
      "players" => players.to_a.map(&:to_s),
      "options" => options.to_s,
      "created_at" => @clock.now.to_i
    }
    payload['statistics'] = GameRoomStatistics::Identity.create(players: requested_players) unless restore
    payload['private_cards'] = GameRoomPrivateCards::VERSION if private_cards
    if [SERVER_RANDOM_DISCOVERY_PROTOCOL, PRIVATE_CARDS_DISCOVERY_PROTOCOL].include?(active_session(table_id).metadata['protocol'].to_i) && !GameRoomServerRandom.actions(game).empty?
      payload['server_random'] = GameRoomServerRandom::VERSION
    end
    if restore != nil
      payload['statistics'] = statistics if statistics
      payload['initial_players'] = restore.fetch(:initial_players, requested_players)
      payload.merge!(restored_clock_metadata(restore, payload.fetch('created_at')))
      payload.merge!("archive_id" => archive_id, "archive_events" => archive.length,
        "event_id_base" => archive.map { |event| event["id"] }.max.to_i)
    end
    # Preparing local state, publishing the checkpoint and uploading the
    # archive can all outlive a seat. Acknowledged starts remain authoritative.
    # Only the final push uses this last local check; no extra per-chunk reads.
    guard = lambda do |current|
      raise StartOwnerChanged unless current.equal?(membership)
      validate_start_owner!(table_id, current, actor)
      validate_start_roster!(table_id, table_for(table_id), requested_players)
      true
    end
    # Checkpoint/archives can span several round trips. Read remote role
    # changes once, even when the SDK has not delivered their notifications.
    if restore || requested_players.any? { |player| GameRoomParticipants.human?(player) && !same_user?(player, actor) }
      raise StartOwnerChanged unless ensure_current(table_id, force: true)
    end
    record = publish_game_start(table_id, payload, actor, guard)
    trim_previous_games(table_id, through) if compact && record
    game_session_from(record)
  end

  private def preflight_game_start(table_id, actor, restore)
    if restore && restore.key?(:statistics)
      unless GameRoomStatistics::Identity.valid?(restore[:statistics], require_started_at: true)
        raise ArgumentError, 'Invalid restored statistics identity'
      end
      statistics = GameRoomStatistics::Identity.copy(restore[:statistics])
    end
    archive = restore && (restore.fetch(:events) + restore.fetch(:seat_changes, [])).sort_by { |item| item['id'] }
    if archive && archive.length > MAX_ARCHIVE_EVENTS
      raise ArchiveTooLarge, "The saved game is too large to restore safely"
    end
    archive_id = restore ? restore.fetch(:archive_id) { SecureRandom.uuid } : nil
    if restore && (!archive_id.is_a?(String) || archive_id.empty? || archive_id.length>64)
      raise ArgumentError, 'Invalid restored archive identity'
    end
    ensure_current(table_id, force: true)
    # Requested capacities are not a grant: use this session's server limits.
    # Preflight the entire import before writing its checkpoint or chunks.
    chunks = if archive
      limits = active_session(table_id).limits
      archive_chunks(archive, archive_id: archive_id, actor: actor,
        byte_limit: limits.fetch('max_stack_entry_bytes'), entry_limit: limits.fetch('max_stack_entries'))
    else
      []
    end
    [statistics, archive, archive_id, chunks]
  end

  # A stack ACK alone does not grant authority. E.g. a different owner may
  # have established an epoch in the gap before the returned sequence.
  # Conversely the reply may have been lost after the start was accepted.
  private def publish_game_start(table_id, payload, actor, guard)
    id = SecureRandom.uuid
    packet = GameRoomEventProtocol.record_packet(kind: "game_started", actor: actor,
      data: content_record(table_id, "game_started", payload))
    begin
      receipt = append_packet(table_id, packet, message_id: id, write_guard: guard)
    rescue StandardError => error
      # Only a restore consumes a private resource. An ordinary unacknowledged
      # start must leave the preceding game intact for the normal sync path.
      raise unless payload.key?("archive_id") && !error.is_a?(GameRoomNetworkErrors::PendingMove) &&
        GameRoomNetworkErrors.read_after_uncertain_write?(error)
      failure = error
    end
    cursor = @mutex.synchronize { @rooms[table_id]&.stack_cursor.to_i }
    if !receipt || cursor < receipt.sequence
      raise StartOwnerChanged unless ensure_current(table_id, force: true)
    end
    record = room_game_starts(table_id).reverse_each.find do |candidate|
      candidate.message_id == id && same_user?(candidate.sender, actor) && candidate.packet == packet
    end
    return record if record
    raise failure if failure
    raise StartOwnerChanged unless same_user?(owner_for(table_id), actor)
    raise GameRoomNetworkErrors::UncertainWrite, "Game activation was not confirmed"
  end

  private def restored_clock_metadata(restore, created_at)
    saved_at = restore[:game_time]
    values = {'clock_offset' => saved_at.nil? ? restore.fetch(:clock_offset).to_i : created_at - saved_at.to_i}
    values['game_started_at'] = restore[:game_started_at] if restore.key?(:game_started_at)
    values
  end

  private def validate_start_owner!(table_id, membership, actor)
    raise StartOwnerChanged unless membership && membership.owner? && same_user?(owner_for(table_id), actor)
  end

  private def validate_start_roster!(table_id, state, requested_players)
    members = connected_users(table_id)
    observers = observer_users(table_id, members: members)
    bots = room_bots(table_id, state)
    missing = requested_players.select do |player|
      if GameRoomParticipants.bot?(player)
        !bots.any? { |bot| same_user?(bot, player) }
      else
        # A legacy controller flag does not create a named bot in this room.
        observers.any? { |observer| same_user?(observer, player) } ||
          !members.any? { |member| same_user?(member, player) }
      end
    end
    raise StartRosterChanged.new(missing) unless missing.empty?
  end

  private def validate_private_start!(table_id, players, restore)
    enabled = active_session(table_id).metadata['private_cards'] == GameRoomPrivateCards::VERSION
    if enabled && (restore || players.any? { |player| GameRoomParticipants.bot?(player) })
      raise ArgumentError, 'Tournament private hands do not support bots or saved games'
    end
    enabled
  end

  def freeze_game(session, frozen: true, expected_boundary: nil, round_pause: false)
    table_id = table_identifier(session["table_id"])
    return false if expected_boundary && active_session(table_id) == nil
    ensure_current(table_id, force: true)
    latest = find_game_session(table_id)
    current = latest.to_h["__id"].to_i == session["__id"].to_i && same_user?(endpoint.user, owner_for(table_id))
    if expected_boundary
      boundary = game_timeline(table_id, session["__id"].to_i).first.last
      # Only release this operation's pause, never a later save, aborted match
      # or a different master's game. The confirmed record is the receipt.
      expected_id = expected_boundary.respond_to?(:message_id) ? expected_boundary.message_id : expected_boundary
      return false unless !frozen && current && boundary && boundary.message_id == expected_id &&
        boundary.packet.dig("data", "frozen") == true && !game_aborted?(table_id, session["__id"])
    end
    raise GameRoomNetworkErrors::GamePaused, "The game controller changed" unless current
    raise GameRoomNetworkErrors::GamePaused, "The game was ended by the master" if game_aborted?(table_id, session["__id"])
    # Return the confirmed write before any subsequent snapshot/network read.
    data = {"session_id" => session["__id"].to_i, "frozen" => frozen == true}
    if round_pause
      data['round_pause'] = {'previous' => session['__game_boundary'].to_s, 'revision' => session['__game_revision'].to_s}
    end
    append_record(table_id, "game_boundary", data, actor: endpoint.user)
  end

  def wait_for_room(table_id, timeout: 10.0)
    wanted = table_identifier(table_id)
    return false if wanted == nil

    deadline = monotonic + [timeout.to_f, 0.0].max
    loop do
      return true if active_session(wanted) != nil
      return false if monotonic >= deadline

      sleep 0.01
    end
  end

  private

  def trim_previous_games(table_id, through)
    return if through <= 0

    session = active_session(table_id)
    return if session == nil || !session.owner?

    ledger = control_ledger(table_id)
    if ledger.anchor
      latest = latest_game_start_record(table_id)
      # Establish a new owner-anchored root before discarding the old chain.
      # If publication is uncertain, the old log remains available in full.
      publish_control(table_id, latest.packet.dig("data", "session_id"), {}, checkpoint_from: through + 1)
    end
    session.stack_trim(through: through)
  rescue StandardError => error
    # The game is already committed. A failed/uncertain trim must not make the
    # caller retry starting it, or remove any additional records speculatively.
    log_warning("previous game cleanup", table_id, error)
  end

  # Discovery and invitation acceptance must apply the same human + bot limit.
  # The native capacity alone only counts connected humans.
  def admit_joined_session(table_id, session, account:)
    return :closed unless invitation_account_current?(account)
    return :closed unless account.first.sessions.to_a.any? { |native| native.equal?(session) }
    attach_session(table_id, session)
    snapshot = room_snapshot(table_id)
    unless invitation_account_current?(account)
      forget_joined_session(table_id, session)
      return :closed
    end
    status = if snapshot == nil
      :closed
    elsif admission_size(snapshot) > snapshot[:table]["max_players"].to_i
      :full
    else
      :joined
    end
    if status == :joined
      # Only the native visit created by this request belongs to its caller.
      # A late completion must not borrow a newer attachment for rollback.
      token, cursor = @mutex.synchronize do
        room = @rooms[table_id]
        [room.attachment, room.stack_cursor] if room && @sessions[table_id].equal?(session)
      end
      return :closed unless token
      # The best-effort public 'joined' message is not a privacy boundary.
      VISIT_CURSORS_LOCK.synchronize { VISIT_CURSORS[session] ||= cursor }
      yield token, snapshot[:table] if block_given?
    else
      release_joined_session(table_id, session)
    end
    status
  rescue ResourceConflict => conflict
    # A concurrent admission may win after the join preflight. Release only
    # this just-joined membership, never the retained resource or its owner.
    begin
      session.leave if invitation_account_current?(account) && !session.closed? && !session.owner?
    rescue StandardError => error
      log_warning('conflicting membership cleanup', table_id, error)
    end
    raise conflict
  rescue StandardError
    begin
      if invitation_account_current?(account)
        release_joined_session(table_id, session)
      else
        forget_joined_session(table_id, session)
      end
    rescue StandardError => error
      log_warning("rejected membership cleanup", table_id, error)
    end
    raise
  end

  def admission_size(snapshot)
    table = snapshot.fetch(:table)
    game = admission_game(table)
    count_bots = !game || game.admission_counts_bots?(game.options_from_json(table['game_options'])) != false
    (snapshot[:members] - snapshot[:observers]).length + (count_bots ? snapshot[:bots].length : 0)
  end

  def admission_game(table)
    @program.send(:game_definition, table['game']) if @program.respond_to?(:game_definition, true)
  rescue StandardError => error
    log_warning('admission game resolution', table['__id'], error)
    nil
  end

  def release_joined_session(table_id, session)
    return unless @mutex.synchronize { @sessions[table_id].equal?(session) }
    # A rejected provisional guest may now be the owner. Its new role was
    # never part of the admission, so it cannot be rolled back here.
    return if !session.closed? && session.owner?
    session.leave unless session.closed?
    forget_joined_session(table_id, session)
  end

  # Session#leave/#close also call close_local in ensure on a failed RPC.
  # Keep the exact native membership alive until the endpoint acknowledges
  # departure (or confirms it is already absent). Never patch the host or
  # infer acknowledgement from a local closed flag/background retry count.
  def confirmed_native_departure(session, guest_only: false)
    connection = @mutex.synchronize { @endpoint }
    operation = session.owner? ? :close : :leave
    return false if guest_only && operation != :leave
    return false if block_given? && (operation != :close || !yield)
    if connection.respond_to?(:leave_session) && connection.respond_to?(:close_session) && session.respond_to?(:close_local)
      unless @endpoint_provider.call.equal?(connection) && connection.sessions.any? { |candidate| candidate.equal?(session) }
        raise GameRoomNetworkErrors::GamePaused, 'The table connection changed while leaving'
      end
      begin
        confirmed = connection.public_send("#{operation}_session", session)
        raise GameRoomNetworkErrors::UncertainWrite, 'Table departure was not confirmed' unless confirmed == true
      rescue StandardError => error
        code = error.respond_to?(:code) ? error.code.to_s : ''
        raise unless GameRoomNetworkErrors.expected?(error) &&
          %w[apps.live_sessions.not_found apps.live_sessions.closed apps.live_sessions.membership_required].include?(code)
      end
      session.close_local(operation == :close ? :closed : :left, confirmed: true, operation: operation)
    else
      # Detached local adapters retain their own synchronous close contract.
      # The supported native host always has the endpoint methods above.
      if defined?(EltenAPI::LiveSessions::Session) && session.is_a?(EltenAPI::LiveSessions::Session)
        raise GameRoomNetworkErrors::GamePaused, 'Confirmed native departure is unavailable'
      end
      confirmed = operation == :close ? session.close : session.leave
      raise GameRoomNetworkErrors::UncertainWrite, 'Table departure was not confirmed' unless confirmed == true
    end
    true
  end

  # An old accepted request may finish after the runtime changes account.
  # Remove only its exact local attachment; do not leave its accepted remote
  # membership or touch a replacement session installed by another operation.
  def forget_joined_session(table_id, session)
    removed = @mutex.synchronize do
      next false unless @sessions[table_id].equal?(session)
      room = room_state(table_id)
      room.finish_visit
      @native_session_ids.delete(session.id.to_s)
      @sessions.delete(table_id)
      retain_inactive_room(table_id)
      true
    end
    emit_presence_change if removed
  end

  def endpoint
    @mutex.synchronize { raise IOError, 'Local transaction view is closed' if @local_view_closed }
    current = @endpoint_provider.call
    changed = @mutex.synchronize do
      raise IOError, 'Local transaction view is closed' if @local_view_closed
      different = !@endpoint.equal?(current)
      @endpoint = current
      @discovered.clear if different
      different
    end
    if changed
      register_invitation_callback(current)
      if current.respond_to?(:on_error)
        current.on_error do |error|
          next if !@endpoint.equal?(current) || !GameRoomNetworkErrors.transient?(error)

          active_table_ids.each { |id| emit_change(id, :network_error, error) }
        end
      end
    end
    current
  end

  def verify_discovery_source!(source)
    raise GameRoomNetworkErrors::GamePaused unless @endpoint_provider.call.equal?(source)
  end

  def discover_pages(sources: [:created, :invited, :public], source: endpoint)
    return [] unless source.respond_to?(:discover_sessions)

    result = []
    seen = {}
    cursor = nil
    loop do
      verify_discovery_source!(source)
      page = source.discover_sessions(
        sources: sources,
        limit: DISCOVERY_LIMIT,
        cursor: cursor
      )
      verify_discovery_source!(source)
      result.concat(page.to_a)
      cursor = page.respond_to?(:next_cursor) ? page.next_cursor : nil
      break if cursor.to_s.empty?
      raise GameRoomNetworkErrors::GamePaused if seen[cursor]
      seen[cursor] = true
    end
    result
  end

  def discover_item(table_id, native_id: nil, source: endpoint)
    discover_pages(source: source).find do |item|
      metadata = item.discovery_metadata
      supported_metadata?(metadata) && metadata["table_id"].to_i == table_id.to_i &&
        (!native_id || item.id.to_s == native_id)
    end
  end

  def attach_supported_session(session)
    metadata = session.metadata.to_h
    return nil if !supported_metadata?(metadata)

    table_id = positive_identifier(metadata["table_id"])
    table_id == nil ? nil : attach_session(table_id, session)
  end

  def attach_session(table_id, session)
    existing = @mutex.synchronize { @sessions[table_id] }
    return existing if existing.equal?(session)
    # Pin the state through callback registration/initial read. Existing IO
    # and subscription leases remain numeric and must never hit a replacement.
    io_started = true
    begin_room_io(table_id)
    existing = @mutex.synchronize do
      room_state(table_id).bind_resource!(session.id.to_s)
      @sessions[table_id]
    end
    return existing if existing.equal?(session)

    attachment = Object.new

    attach_game_message_handler(table_id, session, attachment) if session.respond_to?(:on_message)

    attach_stack_handlers(table_id, session)
    if session.respond_to?(:on_participant_joined)
      session.on_participant_joined { |_participant| note_visit_change(table_id, session, attachment, presence: true) }
    end
    if session.respond_to?(:on_participant_left)
      session.on_participant_left do |participant, reason|
        note_visit_change(table_id, session, attachment, presence: true,
          departed: (participant if reason == :left))
      end
    end
    if session.respond_to?(:on_owner_changed)
      session.on_owner_changed do |_previous, _current|
        current = @mutex.synchronize do
          next false unless @sessions[table_id].equal?(session) &&
            @rooms[table_id]&.attachment.equal?(attachment)
          @rooms[table_id].ownership_token = Object.new
          true
        end
        emit_change(table_id, :table, nil) if current
      end
    end
    if session.respond_to?(:on_discovery_metadata_changed)
      session.on_discovery_metadata_changed { |_metadata| note_visit_change(table_id, session, attachment) }
    end
    if session.respond_to?(:on_closed)
      session.on_closed do |reason|
        current_closed = @mutex.synchronize do
          # A recovered membership may already have replaced this native
          # object. Its delayed close callback must not close the new view or
          # discard the new membership's pending move/private messages.
          current = @sessions[table_id]
          next false if current && !current.equal?(session)
          room = @rooms[table_id]
          next false unless room && room.attachment.equal?(attachment)
          @sessions.delete(table_id)
          room.finish_visit(keep_writes: reason == :expired || reason == :queue_overflow)
          @native_session_ids.delete(session.id.to_s) if session.respond_to?(:id)
          retain_inactive_room(table_id)
          true
        end
        if current_closed
          emit_change(table_id, :closed, nil)
          emit_presence_change
        end
      end
    end
    @mutex.synchronize do
      room = room_state(table_id)
      # The old close callback may arrive after the new visit. Do not copy
      # per-visit input, even if both native objects refer to the same table.
      room.finish_visit(keep_writes: true) if room.attachment && !@sessions[table_id].equal?(session)
      @sessions[table_id] = session
      room.attachment = attachment
      room.content = session_content(session)
      @inactive_rooms.delete(table_id)
      @native_session_ids[session.id.to_s] = table_id if session.respond_to?(:id)
    end
    ensure_current(table_id, force: true) if session.respond_to?(:stack_read)
    emit_presence_change
    session
  ensure
    end_room_io(table_id) if io_started
  end

  def note_visit_change(table_id, session, attachment, presence: false, departed: nil)
    current = @mutex.synchronize do
      room = @rooms[table_id]
      next false unless @sessions[table_id].equal?(session) && room&.attachment.equal?(attachment)
      room.note_departure(departed) if departed
      true
    end
    return unless current
    emit_change(table_id, :table, nil)
    emit_presence_change if presence
  end

  private def attach_stack_handlers(table_id, session)
    return unless session.respond_to?(:on_stack_message)

    session.on_stack_message(with_metadata: true) do |sender, packet, info|
      next unless @mutex.synchronize { @sessions[table_id].equal?(session) }
      ingest_record(
        table_id,
        sequence: info.sequence,
        message_id: info.id,
        sender: sender.user,
        packet: packet,
        native_metadata: info,
        created_at: info.created_at,
        source_session: session
      )
    end
    session.on_stack_gap do |_gap|
      next unless @mutex.synchronize { @sessions[table_id].equal?(session) }
      # Wake the normal synchronizer; do not run a blocking read inside a
      # native callback. A read failure must retain the recovery wake-up.
      emit_change(table_id, :recovery, nil)
    end
  end

  def attach_game_message_handler(table_id, session, attachment)
    session.on_message(with_metadata: true) do |sender, packet, info|
      if info.respond_to?(:private?) && !info.private? && packet.is_a?(Hash) &&
          packet["type"] == "game_room_preview" && packet["version"] == 1 &&
          packet["session_id"].is_a?(Integer) && packet["session_id"].positive? &&
          packet["payload"].is_a?(Hash) && JSON.generate(packet["payload"]).bytesize <= 2048
        @mutex.synchronize do
          room = @rooms[table_id]
          next unless @sessions[table_id].equal?(session) && room&.attachment.equal?(attachment)
          queue = room.public_game_previews
          queue << {sender: sender.user.to_s, session_id: packet["session_id"],
            payload: JSON.parse(JSON.generate(packet["payload"]))}
          queue.shift while queue.length > 64
        end
        next
      end
      next unless info.respond_to?(:private?) && info.private? &&
        info.recipient_user.to_s.casecmp(endpoint.user.to_s).zero? && packet.is_a?(Hash) &&
        packet["type"] == "game_room_private" && packet["version"] == 1 &&
        packet["session_id"].is_a?(Integer) && packet["session_id"].positive? &&
        packet["payload"].is_a?(Hash) && JSON.generate(packet["payload"]).bytesize <= 2048
      delivered = @mutex.synchronize do
        room = @rooms[table_id]
        next false unless @sessions[table_id].equal?(session) && room&.attachment.equal?(attachment)
        queue = room.private_game_messages
        queue << {sender: sender.user.to_s, session_id: packet["session_id"],
          payload: JSON.parse(JSON.generate(packet["payload"]))}
        queue.shift while queue.length > 64
        true
      end
      # Addressed draw delivery wakes the existing snapshot worker. No UI
      # callback performs I/O and no second polling loop is needed.
      emit_change(table_id, :game, packet['session_id']) if delivered && packet['payload']['type'] == 'private_draw_share'
    end
  end

  # The blocking SDK call validates its successful envelope, not this page.
  # Check the complete read boundary before ingesting even its first entry.
  def validate_stack_read_page!(page, session, after:)
    valid = page.is_a?(Hash) && page['session_id'] == session.id.to_s &&
      page['entries'].is_a?(Array) && page['entries'].length <= STACK_PAGE_SIZE &&
      page['cursor'].is_a?(Integer) && page['through'].is_a?(Integer) && page['through'] >= after
    cursor = after
    if valid && page['gap']
      gap = page['gap']
      valid = gap.is_a?(Hash) && gap['from'] == cursor + 1 && gap['to'].is_a?(Integer) &&
        gap['to'] >= gap['from'] && gap['to'] <= page['through']
      cursor = gap['to'] if valid
    end
    if valid
      page['entries'].each do |entry|
        unless entry.is_a?(Hash) && entry['seq'].is_a?(Integer) && entry['seq'] == cursor + 1 && entry.key?('packet')
          valid = false
          break
        end
        cursor = entry['seq']
      end
      valid &&= page['cursor'] == cursor && cursor <= page['through'] &&
        page['has_more'] == (cursor < page['through']) && (cursor > after || page['has_more'] == false)
    end
    raise EltenLink::Error.new('Invalid live session stack page', code: 'invalid_json') unless valid

    page['entries']
  end

  def ensure_current(table_id, force: false, cancellation_token: nil, timeout: nil)
    begin_room_io(table_id)
    session = active_session(table_id)
    return false if session == nil || !session.respond_to?(:stack_read)

    last_sequence = session.respond_to?(:stack_state) ? session.stack_state["last_seq"].to_i : 0
    cursor = @mutex.synchronize { room_state(table_id).stack_cursor.to_i }
    return true if !force && last_sequence <= cursor

    read_options = {}
    read_options[:cancellation_token] = cancellation_token if cancellation_token
    read_options[:timeout] = timeout if timeout
    loop do
      cancellation_token&.raise_if_cancelled!
      page = session.stack_read(after: cursor, limit: STACK_PAGE_SIZE, **read_options)
      return false unless @mutex.synchronize { @sessions[table_id].equal?(session) }
      validate_stack_read_page!(page, session, after: cursor).each do |entry|
        sender = if entry["sender"].is_a?(Hash)
          entry["sender"]["user"].to_s
        elsif session.respond_to?(:participant)
          session.participant(entry["sender_id"])&.user.to_s
        else
          ""
        end
        ingest_record(
          table_id,
          sequence: entry["seq"],
          message_id: entry["message_id"],
          sender: sender,
          packet: entry["packet"],
          native_metadata: entry,
          created_at: entry["created_at"],
          source_session: session
        )
      end
      next_cursor = page["cursor"]
      current = @mutex.synchronize do
        next false unless @sessions[table_id].equal?(session)

        room_state(table_id).stack_cursor = [room_state(table_id).stack_cursor.to_i, next_cursor].max
        room_state(table_id).received_sequences.delete_if { |seq, _| seq <= room_state(table_id).stack_cursor }
        true
      end
      return false unless current
      break unless page["has_more"]

      cursor = next_cursor
    end
    true
  rescue StandardError => error
    log_warning("stack read", table_id, error)
    # Do not present a partial local prefix as a successful server snapshot.
    # The UI's network boundary handles the error and its synchronizer retries.
    raise
  ensure
    end_room_io(table_id)
  end

  def latest_game_start_record(table_id)
    room_game_starts(table_id).last
  end

  def room_game_starts(table_id, records: records_for(table_id, read_only: true))
    @mutex.synchronize do
      cache = @rooms[table_id]&.validated_records
      return cache.fetch(:game_starts) if cache && cache[:records].equal?(records)
    end
    # A concurrent reader may have replaced the snapshot. Its match is not
    # necessarily ours; use only the records authenticated by this read.
    records.select { |record| record.packet['kind'] == 'game_started' }
  end

  # Room roles, chat, options and match boundaries never come from a game
  # action or an archive chunk. Derive this small index from the exact same
  # authenticated snapshot; never use the raw stack to resolve membership.
  def room_lifecycle_records(table_id)
    records = records_for(table_id, read_only: true)
    @mutex.synchronize do
      cache = @rooms[table_id]&.validated_records
      return cache.fetch(:lifecycle) if cache && cache[:records].equal?(records)
    end
    records.select { |record| lifecycle_record?(record) }
  end

  def lifecycle_record?(record)
    kind = record.packet['kind']
    kind != 'game_action' && kind != 'game_archive'
  end

  EMPTY_TIMELINE = [].freeze
  EMPTY_BOUNDARIES = {}.freeze

  # Keep the actual pause/abort records, in order, from this accepted snapshot
  # only. Neither moves nor a long-running room's chat belong on the hot path.
  def extend_boundaries(index, additions)
    return index if additions.empty?
    extra = {}
    additions.each do |item|
      next unless item.packet['kind'] == 'game_boundary'
      (extra[item.packet.dig('data', 'session_id')] ||= []) << item
    end
    return index if extra.empty?
    merged = index.dup
    extra.each { |id, list| merged[id] = (index.fetch(id, EMPTY_TIMELINE) + list).freeze }
    merged.freeze
  end

  def game_timeline(table_id, session_id)
    records = records_for(table_id, read_only: true)
    cache = @mutex.synchronize { @rooms[table_id]&.validated_records }
    if cache && cache[:records].equal?(records)
      return [cache.fetch(:game_boundaries).fetch(session_id, EMPTY_TIMELINE), cache.fetch(:game_revisions)[session_id]]
    end
    # Another reader may have published a different snapshot since our read.
    # Resolve both values from our own accepted records, not that newer index.
    boundaries = []
    revision = nil
    records.each do |item|
      next unless item.packet.dig('data', 'session_id') == session_id
      case item.packet['kind']
      when 'game_boundary' then boundaries << item
      when 'game_action' then revision = item.message_id
      end
    end
    [boundaries, revision]
  end

  def snapshot_validation_inputs(table_id)
    @mutex.synchronize do
      room = @rooms[table_id]
      source = room&.records
      generation = room&.record_generation || 0
      cached = room&.validated_records
      # Use the exact immutable input, not a second copy of the same raw
      # history on every rally. Authority and membership are checked below.
      raw = if cached && cached[:source].equal?(source) && cached[:key].first == generation
        cached.fetch(:input)
      else
        source.to_a.dup
      end
      [source, raw, generation, room&.history_corrections || 0, cached]
    end
  end

  def records_for(table_id, read_only: false)
    source, raw, generation, corrections, cache = snapshot_validation_inputs(table_id)
    native = active_session(table_id)
    anchor = control_metadata(native)[GameRoomTableControl::ANCHOR_KEY]
    metadata = native&.metadata.to_h
    key = [generation, native, anchor]
    if cache && cache[:source].equal?(source) && cache[:key] == key && cache[:metadata] == metadata
      accepted = compact_previous_game_records(table_id, cache[:records], raw: raw,
        source: source, generation: generation, native: native, metadata: metadata)
      return read_only ? accepted : accepted.dup
    end
    ledger = control_ledger(table_id, raw: raw, native: native)
    return [] unless ledger.complete
    # A new-game checkpoint may compact the server log. Preserve this client's
    # already verified older room/chat history, but never trust an unseen raw
    # prefix using the new owner's authority.
    root = ledger.records.first
    prefix_end = root && root.packet["data"]["previous"] == nil ? root.packet["data"]["from"].to_i : 0
    unchanged_prefix = cache && cache[:input] && cache[:source].equal?(source) &&
      cache[:key][1].equal?(native) && cache[:key][2] == anchor && cache[:metadata] == metadata &&
      cache[:corrections] == corrections && cache[:input].length <= raw.length &&
      cache[:input].each_with_index.all? { |record, index| record.equal?(raw[index]) && record.packet.frozen? }
    accepted = if unchanged_prefix
      cache[:records].dup
    else
      cache ? cache[:records].select { |record| record.sequence < prefix_end } : []
    end
    lifecycle = unchanged_prefix ? cache.fetch(:lifecycle) : accepted.select { |record| lifecycle_record?(record) }.freeze
    starts = unchanged_prefix ? cache.fetch(:game_starts) : lifecycle.select { |record| record.packet['kind'] == 'game_started' }.freeze
    boundaries = unchanged_prefix ? cache.fetch(:game_boundaries) : extend_boundaries(EMPTY_BOUNDARIES, lifecycle)
    added_lifecycle = []
    validator = unchanged_prefix ? cache[:validator].restore : RecordValidator.new(accepted, metadata: metadata)
    pending = unchanged_prefix ? raw.drop(cache[:input].length) : raw
    # Native input is sorted at ingestion. Retained records from a previous
    # checkpoint precede its control root, which also belongs to this input.
    # A strictly newer suffix cannot repeat a previously accepted position.
    last_sequence = cache[:input].last&.sequence if unchanged_prefix
    if !accepted.empty? && !pending.empty? && (!last_sequence || pending.any? { |record| record.sequence <= last_sequence })
      retained = accepted.to_h { |record| [record.sequence, true] }
    end
    pending.each do |record|
      next if retained&.key?(record.sequence)
      next unless validator.accept(record, owner: ledger.owner_at(record.sequence), ledger: ledger)
      accepted << record
      added_lifecycle << record if lifecycle_record?(record)
    end
    unless added_lifecycle.empty?
      lifecycle = (lifecycle + added_lifecycle).freeze
      new_starts = added_lifecycle.select { |record| record.packet['kind'] == 'game_started' }
      starts = (starts + new_starts).freeze unless new_starts.empty?
    end
    boundaries = extend_boundaries(boundaries, added_lifecycle)
    revisions = validator.game_revisions
    checkpoint = GameRoomSnapshot.capture(validator)
    owned_metadata, owned_anchor = GameRoomSnapshot.copy([metadata, anchor])
    @mutex.synchronize do
      # Counters restart after pruning. Check the actual collection and native
      # membership too, so a slower reader cannot publish into a rejoined room.
      if source && @rooms[table_id]&.records.equal?(source) &&
          @sessions[table_id].equal?(native) && room_state(table_id).record_generation == generation
        room_state(table_id).validated_records = {key: [generation, native, owned_anchor], records: accepted.freeze, game_starts: starts,
          source: source, input: raw.freeze, corrections: corrections, metadata: owned_metadata, validator: checkpoint, lifecycle: lifecycle,
          game_boundaries: boundaries, game_revisions: revisions}
      end
    end
    accepted = compact_previous_game_records(table_id, accepted.freeze, raw: raw,
      source: source, generation: generation, native: native, metadata: metadata)
    read_only ? accepted : accepted.dup
  end

  # A confirmed server trim is irreversible. Retaining every previous game's
  # moves locally would make a long-lived room grow after every rematch. Keep
  # the already authenticated room history, not obsolete game payloads. This
  # uses native cached state only; it neither trims nor reads the network.
  def compact_previous_game_records(table_id, accepted, raw:, source:, generation:, native:, metadata:)
    return accepted unless native && source && native.respond_to?(:stack_state)
    floor = native.stack_state['trimmed_through'].to_i
    receipts = @mutex.synchronize do
      room = @rooms[table_id]
      next unless room && room.records.equal?(source) && room.record_generation == generation &&
        @sessions[table_id].equal?(native) && !room.pending_move &&
        (floor > room.compacted_game_through || room.compaction_recheck)
      room.recovered_moves.dup
    end
    return accepted unless receipts
    latest = accepted.reverse_each.find { |record| record.packet['kind'] == 'game_started' }
    return accepted unless latest
    ledger = control_ledger(table_id)
    return accepted unless ledger.complete
    root = ledger.records.first
    if ledger.anchor
      return accepted unless root && root.packet.dig('data', 'previous').nil? &&
        root.packet.dig('data', 'from').to_i > floor &&
        root.packet.dig('data', 'from').to_i <= latest.sequence
    end
    through = [floor, latest.sequence - 1].min
    current_id, archive_id = latest.packet['data'].values_at('session_id', 'archive_id')
    protected_keys = receipts.to_h { |record| [[record.sender.downcase, record.message_id], true] } unless receipts.empty?
    obsolete = lambda do |record|
      record.sequence <= through &&
        ((record.packet['kind'] == 'game_action' && record.packet.dig('data', 'session_id') != current_id) ||
         (record.packet['kind'] == 'game_archive' && record.packet.dig('data', 'archive_id') != archive_id)) &&
        !(protected_keys && protected_keys.key?([record.sender.downcase, record.message_id]))
    end
    rows = raw.reject(&obsolete)
    kept = accepted.reject(&obsolete).freeze
    if rows.length != raw.length
      validator = RecordValidator.new(kept, metadata: metadata)
      revisions = validator.game_revisions
      checkpoint = GameRoomSnapshot.capture(validator)
      lifecycle = kept.select { |record| lifecycle_record?(record) }.freeze
      starts = lifecycle.select { |record| record.packet['kind'] == 'game_started' }.freeze
      boundaries = extend_boundaries(EMPTY_BOUNDARIES, lifecycle)
    end
    @mutex.synchronize do
      room = @rooms[table_id]
      return accepted unless room && room.records.equal?(source) && room.record_generation == generation &&
        @sessions[table_id].equal?(native) && !room.pending_move && room.recovered_moves == receipts
      room.compacted_game_through, room.compacted_game_id, room.compacted_archive_id = through, current_id, archive_id
      room.compaction_recheck = false
      return accepted if rows.length == raw.length
      room.records = rows
      room.record_keys = rows.to_h { |record| [[record.sequence, record.message_id], true] }
      room.message_records = rows.to_h { |record| [[record.sender.downcase, record.message_id], record] }
      room.record_generation += 1
      room.history_corrections += 1
      room.control_projection = room.game_projection = nil
      room.validated_records = {key: [room.record_generation, native, GameRoomSnapshot.copy(ledger.anchor)],
        source: rows, input: rows.dup.freeze, records: kept, game_starts: starts, corrections: room.history_corrections,
        metadata: GameRoomSnapshot.copy(metadata), validator: checkpoint, lifecycle: lifecycle,
        game_boundaries: boundaries, game_revisions: revisions}
    end
    kept
  end

  def control_metadata(native)
    return {} unless native&.respond_to?(:discovery_metadata)
    native.discovery_metadata.to_h.select { |key, _| key == GameRoomTableControl::ANCHOR_KEY }
  end

  def control_ledger(table_id, raw: nil, native: active_session(table_id))
    founder = native&.metadata.to_h['owner']
    anchor = control_metadata(native)[GameRoomTableControl::ANCHOR_KEY]
    # Explicit prefixes belong to record validation and are always checked.
    return GameRoomTableControl.new(founder: founder, records: raw, anchor: anchor) if raw
    room, source, generation, cached = @mutex.synchronize do
      state = @rooms[table_id]
      [state, state&.records, state&.record_generation, state&.control_projection]
    end
    if cached && cached[:source].equal?(source) && cached[:native].equal?(native) &&
        cached[:generation] == generation && cached[:founder] == founder && cached[:anchor] == anchor
      return cached[:ledger]
    end
    owned_founder, owned_anchor = GameRoomSnapshot.copy([founder, anchor])
    result = GameRoomTableControl.new(founder: owned_founder, records: source.to_a.dup, anchor: owned_anchor)
    @mutex.synchronize do
      if room && @rooms[table_id].equal?(room) && room.records.equal?(source) &&
          room.record_generation == generation && @sessions[table_id].equal?(native)
        room.control_projection = {source: source, native: native, generation: generation,
          founder: owned_founder, anchor: owned_anchor, ledger: result}
      end
    end
    result
  end

  def command_value(command, key)
    GameRoomEventProtocol.command_value(command, key)
  end

  def owner_for(table_id)
    owner_of_session(active_session(table_id))
  end

  def owner_of_session(session)
    session_owner = session&.respond_to?(:owner) ? session.owner&.user.to_s : ""
    return session_owner if !session_owner.empty?

    session&.metadata.to_h["owner"].to_s
  end

  def active_session(table_id)
    @mutex.synchronize do
      session = @sessions[table_id]
      if session != nil && session.respond_to?(:closed?) && session.closed?
        @sessions.delete(table_id)
        retain_inactive_room(table_id)
        session = nil
      end
      session
    end
  end

  def active_table_ids
    @mutex.synchronize { @sessions.keys.dup }
  end

  def supported_metadata?(metadata)
    metadata.is_a?(Hash) &&
      metadata["kind"].to_s == KIND &&
      metadata_numeric_fields_valid?(metadata) &&
      [PROTOCOL, FEATURE_DISCOVERY_PROTOCOL, LIFECYCLE_DISCOVERY_PROTOCOL, NAMED_SEATS_DISCOVERY_PROTOCOL,
        THINKING_TIME_DISCOVERY_PROTOCOL, CURRENT_DISCOVERY_PROTOCOL, SERVER_RANDOM_DISCOVERY_PROTOCOL,
        PRIVATE_CARDS_DISCOVERY_PROTOCOL, CONTENT_DISCOVERY_PROTOCOL].include?(metadata["protocol"].to_i) &&
      positive_identifier(metadata["table_id"]) != nil && private_metadata_valid?(metadata)
  end

  def metadata_numeric_fields_valid?(metadata)
    %w[protocol created_at max_players bot_count player_count].all? do |key|
      value = metadata[key]
      next true if key == 'max_players' && value == false # Historical default capacity.
      value == nil || value.is_a?(String) || value.is_a?(Integer) ||
        (value.is_a?(Float) && value.finite?)
    end
  end

  def private_metadata_valid?(metadata)
    tournament = metadata.key?('tournament_match') || metadata.key?('match_ref')
    required = tournament && GameRoomPrivateCards.supported?(metadata['game'])
    return !metadata.key?('private_cards') unless required
    metadata['protocol'] == PRIVATE_CARDS_DISCOVERY_PROTOCOL && metadata['private_cards'] == GameRoomPrivateCards::VERSION
  end

  # Discovery has a smaller budget than the private session metadata. Reserve
  # room for the owner-only control anchor even before the first handover.
  # Keep the complete options (including custom profiles), never substitute
  # defaults just to fit the public description.
  def compact_discovery(metadata)
    result = content_discovery(metadata)
    if result.key?('tournament_match')
      result['match_ref']=GameRoomTournamentMarker.pack(result.delete('tournament_match'))
    end
    result.delete('statistics_room_id')
    # Optional roster information must never evict settings or control anchors.
    result.delete('roster') if JSON.generate(result).bytesize > DISCOVERY_BYTES && !result.key?('game_options')
    if result.key?('game_options')
      options = result['game_options'].to_s
      raise ArgumentError, 'Game options are too large' if options.bytesize > MAX_OPTIONS_BYTES
      result.delete('options_z')
      if JSON.generate(result).bytesize > DISCOVERY_BYTES - 120
        result.delete('game_options')
        result['options_z'] = Base64.strict_encode64(Zlib::Deflate.deflate(options))
      end
    end
    result.delete('roster') if JSON.generate(result).bytesize > DISCOVERY_BYTES
    raise ArgumentError, 'Table discovery metadata is too large' if JSON.generate(result).bytesize > DISCOVERY_BYTES
    result
  end

  def discovery_options(metadata)
    return metadata['game_options'].to_s unless metadata.key?('options_z')
    compressed = Base64.strict_decode64(metadata['options_z'].to_s)
    raise ArgumentError, 'Invalid table options' if compressed.bytesize > DISCOVERY_BYTES
    inflater = Zlib::Inflate.new
    output = String.new(encoding: Encoding::BINARY)
    inflater.inflate(compressed) do |chunk|
      raise ArgumentError, 'Table options are too large' if output.bytesize + chunk.bytesize > MAX_OPTIONS_BYTES
      output << chunk
    end
    raise ArgumentError, 'Incomplete table options' unless inflater.finished? && inflater.total_in == compressed.bytesize
    output.force_encoding(Encoding::UTF_8)
    raise ArgumentError, 'Invalid table options' unless output.valid_encoding? && JSON.parse(output).is_a?(Hash)
    output
  ensure
    inflater&.close
  end

  def participant_metadata(table_id)
    { "table_id" => table_id.to_i, "client" => "elten_game_room" }
  end

  def table_identifier(value)
    raw = if value.is_a?(Hash)
      value["__id"] || value["id"] || value["table_id"]
    else
      value
    end
    positive_identifier(raw)
  end

  def native_resource_id(table)
    return unless table.is_a?(Hash)
    value = table['__live_session_id']
    value if value.is_a?(String) && !value.empty?
  end

  def verify_room_resource!(table_id, native_id)
    @mutex.synchronize do
      resource = @rooms[table_id]&.resource_id
      if resource && resource != native_id
        raise ResourceConflict, 'The table connection changed'
      end
    end
  end

  def positive_identifier(value)
    number = Integer(value.to_s, 10)
    number if number.positive?
  rescue ArgumentError, TypeError
    nil
  end

  def unused_identifier
    loop do
      id = SecureRandom.random_number(2_000_000_000) + 1
      return id unless @mutex.synchronize { @rooms.key?(id) || @sessions.key?(id) }
    end
  end

  def unused_game_identifier(table_id)
    # Old imported game payloads may already be compacted. Their accepted
    # start markers still reserve IDs even when the archive cannot materialize.
    used = game_start_records(table_id).map { |record| record.packet['data']['session_id'] }
    loop do
      id = SecureRandom.random_number(2_000_000_000) + 1
      return id if !used.include?(id)
    end
  end

  def bounded_capacity(value)
    [[value.to_i, 2].max, MAX_CAPACITY].min
  end

  def normalize_time(value)
    return value.to_i if value.respond_to?(:to_i) && value.to_i.positive?

    @clock.now.to_i
  end

  def unique_users(users)
    users.to_a.each_with_object([]) do |user, result|
      value = user.to_s
      next if value.empty? || result.any? { |candidate| same_user?(candidate, value) }

      result << value
    end
  end

  def same_user?(first, second)
    !first.to_s.empty? && first.to_s.casecmp(second.to_s) == 0
  end

  def monotonic
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  rescue Exception
    Time.now.to_f
  end

  def log_warning(stage, table_id, error)
    return if !defined?(Log)

    suffix = table_id == nil ? "" : " for table #{table_id}"
    Log.warning("ELTEN Game Room LiveSessions #{stage} failed#{suffix}: #{error.class}: #{error.message}")
  end
end

require_relative 'live_session_record_validator'
require_relative 'live_session_retention'
GameRoomLiveSessionStore.include(GameRoomLiveSessionStore::Retention)
require_relative 'live_session_discovery'
GameRoomLiveSessionStore.include(GameRoomLiveSessionStore::Discovery)

require_relative 'live_session_room_state'

require_relative "live_session_projections"

require_relative "live_session_writer"
require_relative "live_session_tournament_presence"
require_relative "live_session_private_cards"

require_relative "live_session_invitations"

require_relative "live_session_archive"
require_relative "live_session_voice"
