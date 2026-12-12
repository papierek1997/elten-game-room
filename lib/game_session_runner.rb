require "monitor"
require_relative "game_snapshot"
require_relative "game_session_contracts"
require_relative "game_sync"
require_relative "game_bots"
require_relative "game_simulation"
require_relative "game_session_clock"
require_relative "game_round_pause"
require_relative "game_execution_policy"
require_relative "game_background_policy"
require_relative "tournament_presence"

# One executor for turn-based automatic actions, in foreground AND background.
# The screen owns presentation and input; this object never calls a control,
# speaks, pumps the UI, or decides an action outside the game's normal policy.
class GameRoomSessionRunner
  class StaleView < StandardError; end
  CapturedSurface = Struct.new(:submission_action)
  INTERVAL = 0.05

  # ELTEN can open another instance above Messages while an earlier instance
  # still owns a covered game. They must not both drive the same account/table.
  # The active screen wins; while all are covered, the most recent one wins.
  # Handover reconciles once, not periodically, and preserves an outage delay.
  class ExecutionGroup
    attr_reader :operation

    def initialize
      @operation, @members_lock = Monitor.new, Mutex.new
      @members, @executor, @used, @retry_at = [], nil, false, 0.0
      @control_users = 0
    end

    def add(runner); @members_lock.synchronize { @members << runner }; end
    def remove(runner); @members_lock.synchronize { @members.delete(runner); @members.empty? && @control_users.zero? }; end
    def retain_control; @members_lock.synchronize { @control_users += 1 }; end
    def release_control; @members_lock.synchronize { @control_users -= 1; @members.empty? && @control_users.zero? }; end

    def activate(runner)
      members = @members_lock.synchronize { @members.dup }.reject(&:closed?)
      selected = members.reverse.find { |member| !member.covered? } || members.last
      return [false, false, 0.0] unless selected.equal?(runner)
      changed = !@executor.equal?(runner)
      reconcile = changed && @used
      @executor, @used = runner, true
      [true, reconcile, [@retry_at - Process.clock_gettime(Process::CLOCK_MONOTONIC), 0.0].max]
    end

    def defer(delay)
      @retry_at = [@retry_at, Process.clock_gettime(Process::CLOCK_MONOTONIC) + delay].max
    end
  end
  GROUPS_LOCK = Mutex.new
  GROUPS = {}

  # UI management uses the same account/table boundary as the executor. In
  # particular no old-owner bot may seal a choice between validation and
  # ownership transfer. Do not hold this across a UI dialog or another table.
  def self.synchronize_table(program:, table_id:, viewer:, &operation)
    key = [program.class, table_id.to_i, viewer.to_s.downcase]
    group = GROUPS_LOCK.synchronize do
      value = GROUPS[key] ||= ExecutionGroup.new
      value.retain_control
      value
    end
    group.operation.synchronize(&operation)
  ensure
    GROUPS_LOCK.synchronize do
      GROUPS.delete(key) if group && group.release_control && GROUPS[key].equal?(group)
    end
  end

  def initialize(program:, transport:, repository:, game:, session:, table:,
    owner:, viewer:, room_snapshot_provider:, context:, game_status_changed: nil,
    covered: nil, activity_repository: nil, statistics_observer: nil, action_context_observer: nil, completion_observer: nil,
    tournament_presence: nil)
    @action_context_observer = action_context_observer
    @program, @transport, @repository = program, transport, repository
    @game = game.build_session_game
    @session, @table = copy(session), copy(table)
    @owner, @viewer = owner.to_s, viewer.to_s
    @table_id = (table["__id"] || table["id"]).to_i
    @room_snapshot_provider, @game_status_changed = room_snapshot_provider, game_status_changed
    @activity_repository = activity_repository
    @statistics_observer = statistics_observer
    @completion_observer = completion_observer
    @tournament_presence = tournament_presence
    @context_template = context
    @context_identity = GameRoomSessionContracts::SessionIdentity.from_row(@session)
    @clock = GameRoomSessionClock.new
    @coordinator = GameRoomBots::Coordinator.new
    @planning_game = game.build_session_game
    @turn = repository.bot_turn_controller(@table_id)
    @operation = Monitor.new
    @state_lock = Mutex.new
    @wake = ConditionVariable.new
    @closed = false
    @view = nil
    @ui_thread = Thread.current
    @covered = covered || -> { GameRoomBackgroundPolicy.covered?(@ui_thread, program: @program) }
    @feed = transport.subscribe_game_session(@table_id)
    @sync = GameRoomSync::Controller.new(transport: @feed, table_id: @table_id,
      session_id: repository.session_id(session))
    @dirty = true
    @errors = Queue.new
    @pending_action_error = nil
  end

  def start
    return self if @thread
    runtime = @program.class.app_runtime if @program.class.respond_to?(:app_runtime)
    register_execution_group
    @program.class.manage(self) if @program.class.respond_to?(:manage)
    @thread = Thread.new do
      Thread.current.report_on_exception = false
      work = -> do
        until closed?
          step
          @state_lock.synchronize { @wake.wait(@state_lock, INTERVAL) unless @closed }
        end
      end
      if runtime && defined?(Programs) && Programs.respond_to?(:with_runtime)
        Programs.with_runtime(runtime) { work.call }
      else
        work.call
      end
    ensure
      @feed.close
      unregister_execution_group
      @program.class.release(self) if @program.class.respond_to?(:release)
    end
    self
  rescue Exception
    @feed.close
    unregister_execution_group
    @program.class.release(self) if @program.class.respond_to?(:release)
    raise
  end

  # Called exclusively by the UI thread. Plain data is copied, never controls.
  # A visible screen acknowledges presentation before another automatic move;
  # a covered screen need not acknowledge every intermediate position unless
  # the game explicitly paces its turns through the same presentation queue.
  def publish_view(session:, replay:, busy:, context:, surface: nil)
    captured = @view_revision
    unless captured && captured.matches?(session, replay)
      captured = GameRoomSessionContracts::ViewRevision.new(session: session, replay: replay, repository: @repository)
      @view_revision = captured
    end
    value = {identity: captured.identity, revision: captured.revision,
      busy: busy, local_data: copy(context.local_data), surface: nil}
    identity = @game.automatic_surface_identity(replay)
    if identity && surface&.respond_to?(:submission_action)
      value[:surface_identity] = copy(identity)
      value[:surface] = CapturedSurface.new(copy(surface.submission_action))
    end
    @state_lock.synchronize { @view = value; @wake.signal }
  end

  # Used only INSIDE a Tasks worker, never around a UI wait or loop_update.
  def synchronize(&block)
    (@execution_group&.operation || @operation).synchronize(&block)
  end

  # Human input and automatic actions share the same commit boundary. Reject a
  # stale view before action_for can consume a hidden answer or randomness.
  def submit(session:, replay:, selection:, actor:, controller: false, explain_rejection: false)
    confirmed = nil
    result = synchronize do
      raise @internal_error if @internal_error
      raise StaleView if closed? || !activate_executor
      # This boundary is before refresh, action_for and any append. Unlike an
      # unknown write outcome, this specific request is safe to hold locally.
      if @sync.waiting?
        raise StaleView unless explain_rejection
        next [:not_yet_sent, nil, recovery_delay]
      end
      refresh(force: @sync.recovery_pending?)
      raise StaleView unless @snapshot && !@session["__frozen"] && !@session["__aborted"] &&
        GameRoomSessionContracts::SessionIdentity.from_row(session) == GameRoomSessionContracts::SessionIdentity.from_row(@session) && @session["__control_ready"] != false &&
        GameRoomParticipants.includes?(@replay.players, actor)
      unless revision(replay) == revision(@replay) || @game.concurrent_session_input?(replay, @replay, selection)
        raise StaleView unless explain_rejection
        next [:stale_view, nil, @game.move_error_for(:stale_view, selection: selection, replay: @replay, actor: @viewer)]
      end
      result = commit(selection, actor, controller: controller)
      # A stack ACK proves storage, not acceptance by the game's reducer. A
      # deadline or another player's action can win while this write is in
      # flight. Check the confirmed local projection, without another poll,
      # before clearing a human's draft or announcing a successful action.
      if result.first == :ok
        snapshot = @repository.snapshot_for(@session, read_only: true)
        if snapshot
          receipt = GameRoomSessionContracts::ActionReceipt
          events = receipt.confirmed_input(snapshot.events, result.last, @repository)
          confirmed = @game.replay(snapshot.session, events, @repository)
          unless receipt.accepted?(confirmed.accepted_events, result.last, @repository)
            return [:stale_view, nil] unless explain_rejection
            return [:stale_view, nil, @game.move_error_for(:stale_view, selection: selection, replay: confirmed, actor: @viewer)]
          end
        else
          return [:stale_view, nil]
        end
      elsif explain_rejection && result.first != :oversized_session_action
        # Price limits and legal moves can change while the edit was open.
        # Format for this viewer against the same locked projection that
        # rejected the move; do not copy/private-export replay or poll again.
        message = @game.move_error_for(result.first, selection: selection, replay: @replay, actor: @viewer)
        next [result.first, nil, message]
      end
      result
    end
    # Inline forms can use this exact accepted projection without replaying
    # only their own rows. Never call back while holding the operation lock.
    yield confirmed if block_given? && confirmed
    result
  end

  # The normal controller owns this room-wide pause. Revalidate under the same
  # operation lock as deals/bots; a captured shortcut cannot pause a new hand.
  def toggle_round_pause(session:, replay:)
    synchronize do
      raise @internal_error if @internal_error
      return :stale_view if closed? || !activate_executor || @sync.waiting?
      refresh
      return :stale_view unless @snapshot && @replay && !@replay.finished? &&
        GameRoomSessionContracts::SessionIdentity.from_row(session) == GameRoomSessionContracts::SessionIdentity.from_row(@session) &&
        revision(replay) == revision(@replay) && !@session['__aborted'] && @session['__control_ready'] != false
      return :unavailable unless GameRoomParticipants.same?(@owner, @viewer)
      # Interpret the control the player actually saw. A lost acknowledgement
      # can leave that control on screen after the pause was already stored.
      paused = session['__round_pause'] == true
      return :stale_view if paused != (@session['__round_pause'] == true) ||
        session['__game_boundary'] != @session['__game_boundary']
      return :unavailable if !paused && (@session['__frozen'] || !round_pause_active?)
      receipt = @transport.freeze_game(@session, frozen: !paused, round_pause: true,
        expected_boundary: paused ? @session['__game_boundary'] : nil)
      @dirty = true
      confirmed = @repository.snapshot_for(@session, read_only: true)
      return :stale_view unless receipt && confirmed &&
        confirmed.session['__game_boundary'] == receipt.message_id &&
        (confirmed.session['__round_pause'] == true) == !paused
      :ok
    end
  end

  def close
    @state_lock.synchronize { @closed = true; @wake.broadcast }
    @feed.close
    # An in-flight bounded request may still finish. Never kill an uncertain
    # write. GameScreen waits through Tasks on exit before closing its services.
    nil
  end

  def closed?; @state_lock.synchronize { @closed }; end
  def alive?; @thread&.alive?; end
  def join; @thread&.join; end
  def covered?; @covered.call; end

  # Immutable-by-ownership: only the worker replaces this packet; UI copies it
  # before use. No network request or wait for an in-flight write on this path.
  def presentation_snapshot
    @state_lock.synchronize { @presentation_snapshot }
  end

  # Foreground may adopt a complete read already prepared by the worker, not
  # an old presentation retained during an outage or an unconfirmed write.
  # This never takes the operation lock or acknowledges a visible game state.
  def ready_presentation_snapshot
    @state_lock.synchronize do
      @presentation_snapshot unless @closed || @internal_error || @dirty || @sync.recovery_pending?
    end
  end

  def take_error
    # A covered screen may return after the worker has already recovered.
    # Do not turn that historical failure into a fresh UI outage.
    return nil unless @internal_error || @history_refusal || @sync.recovery_pending?
    @errors.pop(true)
  rescue ThreadError
    nil
  end

  def recovery_delay
    return 0.0 unless @sync.waiting?
    [@sync.next_reconcile_at - Process.clock_gettime(Process::CLOCK_MONOTONIC), 0.0].max
  end

  def take_action_error(session, replay)
    # A previous form can still tick when a newer view has already failed.
    # Consume only the matching failure, never a concurrent replacement.
    pending = @pending_action_error
    return unless pending && pending.first == [@repository.session_id(session), revision(replay), session['__control_epoch']]
    @state_lock.synchronize do
      return unless pending.equal?(@pending_action_error)
      @pending_action_error = nil
      pending.last
    end
  end

  # Public for deterministic lifecycle/clock regression tests. Production has
  # exactly one caller, the managed worker above.
  def step
    return if closed? || @internal_error
    bot_work = nil
    @transport.dispatch_pending_events
    synchronize do
      return if closed?
      # Trimming may free native space without delivering a new game row.
      # Only a runner that actually received StackFull inspects this cheap
      # local state; a full room never causes an automatic network probe.
      @dirty = true if @history_refusal && update_history_refusal
      event = @sync.next_event
      if event&.kind == :closed
        close
        return
      end
      @dirty = true if event
      unless activate_executor && !@sync.waiting?
        @presence_clock = nil
        return
      end
      verified = @turn.verification_due?
      refresh(force: verified || event&.kind == :recovery) if @dirty || verified
      return unless @snapshot && @replay && !@history_refusal
      return if reconcile_tournament_presence
      return if closed? || @session["__frozen"] || @session["__aborted"] || @session["__control_ready"] == false
      update_table_status
      return if @replay.finished? || @sync.recovery_pending?
      view = current_view
      covered = covered?
      return unless covered && !@game.paced_event_presentation? || (view && view[:revision] == poll_revision && !view[:busy])
      return if round_pause_active?
      bot_work = prepare_bot unless perform_automatic(view)
    end
    perform_bot(bot_work) if bot_work
  rescue StandardError => error
    @presence_clock = nil
    @dirty = true
    if GameRoomNetworkErrors.history_full?(error)
      synchronize { remember_history_refusal(error) }
    elsif GameRoomNetworkErrors.expected?(error) || GameRoomNetworkErrors.cancelled?(error)
      @sync.failed!(error)
      synchronize { @execution_group&.defer(recovery_delay) }
      @turn.defer_verification
    else
      # Do not repeatedly execute a broken action or pretend it is an outage.
      # The UI receives the exception once; no leave/close is sent to the room.
      @internal_error = error
      @errors.clear # A recovered, undelivered network error cannot hide this fault.
    end
    @errors << error if @errors.empty?
    Log.warning("ELTEN Game Room session runner failed: #{error.class}: #{error.message}\n#{Array(error.backtrace).first(8).join("\n")}") if defined?(Log)
  end

  private

  def remember_history_refusal(error)
    @history_refusal ||= [@repository.session_id(@session), @transport.game_history_space(@table_id), error]
  end

  def update_history_refusal
    return unless @history_refusal
    session_id, previous = @history_refusal
    if session_id != @repository.session_id(@session)
      @history_refusal = nil
      true
    else
      space = @transport.game_history_space(@table_id)
      # The membership may have expired between the refusal and the first
      # quota read. A new membership supplies the missing confirmed snapshot.
      if space && space[:free].positive? &&
        (!previous || space[:trimmed] > previous[:trimmed] || space[:capacity] > previous[:capacity])
        @history_refusal = nil
        # A previous timeout can predate the final capacity refusal. Only
        # reconciliation of the original UUID may complete that move.
        @sync.request_recovery! if @transport.pending_move_error(@table_id)
        true
      elsif space && !previous
        @history_refusal[1] = space
        false
      end
    end
  end

  def register_execution_group
    @execution_key = [@program.class, @table_id, @viewer.downcase]
    GROUPS_LOCK.synchronize do
      @execution_group = GROUPS[@execution_key] ||= ExecutionGroup.new
      @execution_group.add(self)
    end
  end

  def unregister_execution_group
    GROUPS_LOCK.synchronize do
      if @execution_group && @execution_group.remove(self)
        GROUPS.delete(@execution_key) if GROUPS[@execution_key].equal?(@execution_group)
      end
    end
  end

  def activate_executor
    return true unless @execution_group
    active, reconcile, delay = @execution_group.activate(self)
    if reconcile
      @dirty = true
      @sync.request_recovery!(delay: delay)
    end
    active
  end

  def refresh(force: false)
    @sync.synchronize do
      @automatic_option_key = nil
      @cached_bot_delay_revision = nil
      @poll_events = @poll_revision = nil
      room = @room_snapshot_provider.call
      unless room
        @snapshot = @replay = nil
        close
        return
      end
      @room, @table = room, copy(room.table)
      @owner = @table["owner"].to_s
      latest_id = @repository.latest_session_id_for_table(@table)
      if latest_id.positive? && latest_id != @repository.session_id(@session)
        next_session = @repository.session_by_id(latest_id, table: @table)
        raise StaleView unless next_session
        @session = next_session
        @sync.update_session(latest_id)
      end
      snapshot = @repository.snapshot_for(@session, force_events: force && !@sync.reconciled?, read_only: true)
      unless snapshot
        @snapshot = @replay = nil
        return
      end
      @snapshot, @session = snapshot, snapshot.session
      @replay = @game.replay(@session, snapshot.events, @repository)
      update_history_refusal
      if !@history_refusal && (reconcile_departed_players || reconcile_membership_action)
        snapshot = @repository.snapshot_for(@session, read_only: true)
        @snapshot, @session = snapshot, snapshot.session
        @replay = @game.replay(@session, snapshot.events, @repository)
        room = @room_snapshot_provider.call || room
        @room, @table = room, copy(room.table)
        @owner = @table['owner'].to_s
      end
      @statistics_observer&.call(@session, @replay)
      @completion_observer&.call(@session,@replay,snapshot.events) if @replay.finished? || GameRoomTournamentPresence.ended?(@session)
      @turn.observe(session_id: @repository.session_id(@session), events: snapshot.events, verified: force) do |**scope|
        @repository.confirmed_event_ids(@session, **scope)
      end
      # Named bots have their own seats, not legacy controller records. A
      # former owner may still hold their confirmed local envelopes, too.
      cleanup_actors = [@viewer, *controlled_actors, *@replay.players.select { |actor| GameRoomParticipants.bot?(actor) }]
      @game.cleanup_session_answers(@replay, session_id: @repository.session_id(@session),
        actors: cleanup_actors.uniq, hidden_submissions: @context_template.hidden_submissions)
      presentation = copy(GameRoomSessionContracts::PresentationSnapshot.new(session: @session, table: @table, replay: @replay, members: room.members,
        activity: @activity_repository ? @activity_repository.entries_for(@table, viewer: @viewer) : [],
        snapshot: snapshot, room: room))
      @state_lock.synchronize { @presentation_snapshot = presentation; @dirty = false }
    end
    @errors.clear unless @sync.recovery_pending? || @history_refusal
  end

  # A rematch or a replacement can reuse both the revision and the rally
  # number. Never apply the last UI draft/point to a different controller.
  # Pending native writes have their own receipt and are not cleared here.
  def current_view
    view = @state_lock.synchronize { @view }
    view if view && view[:identity] == GameRoomSessionContracts::SessionIdentity.from_row(@session)
  end

  def context(automatic: false)
    view = current_view
    local = if view
      view[:local_data]
    elsif @context_identity == GameRoomSessionContracts::SessionIdentity.from_row(@session)
      @context_template.local_data
    end
    GameRoomGames::ActionContext.new(
      session_id: @repository.session_id(@session), table_id: @table_id,
      hidden_submissions: @context_template.hidden_submissions,
      random_source: @context_template.random_source,
      server_random: @session['__server_random'] == GameRoomServerRandom::VERSION,
      options: automatic ? poll_options : @game.options_from_json(@session['options']), table_owner: @owner,
      local_data: local,
      now: @clock.public_send(@game.precise_action_clock? ? :now_f : :now, @session)
    )
  end

  # A passive clock check may run twenty times per second. Retain only the
  # normalized options for this snapshot, not its clock, local draft or actor.
  # A bot decision and every actual commit still validate the current options.
  def poll_options
    raw = @session['options']
    catalog = @game.content_registry
    return @game.options_from_json(raw) unless catalog.respond_to?(:cache_token)

    key = [raw, catalog.cache_token, GameRoomLocalization.cache_token]
    unless @automatic_option_key == key
      @automatic_options = GameRoomSnapshot.capture(@game.options_from_json(raw))
      key[0] = raw.dup.freeze if raw.is_a?(String)
      @automatic_option_key = key
    end
    @automatic_options.restore
  end

  # Only the idle polling loop reads this worker-owned projection. A refresh
  # can reconstruct it twice, but no polling runs until both are complete.
  # Incoming UI moves and completed plans still validate the current log.
  def poll_revision
    events = @replay.accepted_events
    return @poll_revision if @poll_revision && @poll_events.equal?(events)
    @cached_bot_delay_revision = nil
    # Many reducers select original entries into an ordinary array. Reuse
    # the sealed source only when every row is literally the same. Never
    # trust an equal length/last ID, nor freeze a producer's mutable input.
    source = @snapshot.events
    if events.instance_of?(Array) && source.is_a?(GameRoomSnapshot::EventLog) && source.owned?
      sealed = source.sealed_selection(events)
      events = @replay.accepted_events = sealed if sealed
    end
    return revision(@replay) unless events.is_a?(GameRoomSnapshot::Log) && events.owned?
    @poll_events = events
    @poll_revision = revision(@replay)
  end

  def perform_automatic(view)
    ctx = nil
    key = [@repository.session_id(@session), poll_revision, @session['__control_epoch']]
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    retrying = @automatic_retry_key == key
    if @automatic_retry_key && !retrying
      @automatic_retry_key = @last_action_error = nil
      @state_lock.synchronize { @pending_action_error = nil }
    end
    return false if retrying && now < @automatic_retry_at
    if GameRoomParticipants.same?(@viewer, @owner)
      controlled_actors.each do |seat|
        next unless @game.automatic_action_allowed?(@replay, seat, table_owner: @owner)
        selection = @game.automatic_action(@replay, seat, context: ctx ||= context(automatic: true))
        return execute_automatic(selection, seat, key, now, controller: true) if selection
      end
    end
    # The last UI-owned answer snapshot can be submitted at its real deadline
    # without ever reading an EditBox in this thread. The identity above keeps
    # that draft in its own round; action_for validates the current phase.
    if !controlled_actors.include?(@viewer) && view && view[:surface] &&
        view[:surface_identity] && view[:surface_identity] == @game.automatic_surface_identity(@replay)
      local = @game.automatic_surface_action(@replay, @viewer, surface: view[:surface], context: ctx ||= context(automatic: true))
      return execute_automatic(local, @viewer, key, now) if local
    end
    return false unless @game.automatic_action_allowed?(@replay, @viewer, table_owner: @owner)
    return false if controlled_actors.include?(@viewer) && !GameRoomParticipants.same?(@owner, @viewer)
    actor = @game.automatic_actor(@replay, @viewer, table_owner: @owner)
    return false if actor.to_s.empty?
    ctx ||= context(automatic: true)
    return false if @automatic_checked == key && !retrying &&
      !@game.automatic_action_due?(@replay, actor, context: ctx)
    @automatic_checked = key
    selection = @game.automatic_action(@replay, actor, context: ctx)
    unless selection
      # The retry completed without an action. Keep this revision checked;
      # only a new revision or the normal game deadline needs another check.
      @automatic_retry_key = nil if retrying
      return false
    end
    execute_automatic(selection, actor, key, now, controller: !GameRoomParticipants.same?(actor, @viewer))
  end

  def execute_automatic(selection, actor, key, now, controller: false)
    # Match the visible screen's moderation route. An observing host can save
    # or resume a game, but never submit another player's ordinary input.
    if GameRoomParticipants.same?(@viewer, @owner) && @game.moderator_action?(selection)
      actor = @replay.players.first
      controller = !GameRoomParticipants.same?(actor, @viewer)
    end
    status = commit(selection, actor, controller: controller).first
    if status == :ok
      @automatic_retry_key = @last_action_error = nil
      @state_lock.synchronize { @pending_action_error = nil } if @pending_action_error
      true
    else
      @automatic_retry_key, @automatic_retry_at = key, now + 1.0
      unless @last_action_error == [key, status]
        @last_action_error = [key, status]
        @state_lock.synchronize { @pending_action_error = @last_action_error }
        Log.warning("ELTEN Game Room automatic action was rejected: #{@game.id}, #{status}") if defined?(Log) && status != :local_storage_unavailable
      end
      false
    end
  end

  def prepare_bot
    return nil unless GameRoomParticipants.same?(@owner, @viewer)
    actor = @coordinator.pending_bot(@game, @replay, controlled_actors: controlled_actors)
    return nil unless actor
    retry_key = [@repository.session_id(@session), poll_revision, @session['__control_epoch'], actor]
    return nil if @empty_bot_retry_key == retry_key &&
      Process.clock_gettime(Process::CLOCK_MONOTONIC) < @empty_bot_retry_at
    ctx = context
    rev = @snapshot.events.equal?(@poll_events) ? @poll_revision.to_legacy : @repository.events_revision(@snapshot.events)
    @turn.schedule_decision(session_id: @repository.session_id(@session), actor: actor,
      revision: bot_wait_revision(rev), delay: @game.bot_move_delay(@replay, actor, context: ctx))
    lease = @turn.acquire(session_id: @repository.session_id(@session), actor: actor, revision: rev)
    return nil unless lease
    {lease: lease, actor: actor, context: ctx, session: copy(@session), replay: copy(@replay),
      revision: poll_revision, players: @repository.players_for(@session), controlled_actors: controlled_actors,
      empty_retry_key: retry_key}
  rescue Exception
    @turn.cancel(lease) if lease
    raise
  end

  def bot_wait_revision(revision)
    return @game.bot_delay_revision(@replay, revision) unless @game.cache_bot_delay_revision?
    @cached_bot_delay_revision ||= @game.bot_delay_revision(@replay, revision)
  end

  # Planning has its own game/caches and an immutable input snapshot. It must
  # not hold the commit lock: UNO interceptions, Makao declarations and chat
  # remain usable while a strategy is calculating. Revalidate before writing.
  def perform_bot(work)
    lease, session, replay = work.values_at(:lease, :session, :replay)
    begin
      return false if closed?
      @planning_game.prepare_view(replay, work[:actor], context: work[:context])
      decision = GameRoomExecutionPolicy.bot_decision(game: @planning_game, session: session, replay: replay,
        repository: @repository, coordinator: @coordinator, context: work[:context], players: work[:players],
        controlled_actors: work[:controlled_actors])
      return false if closed?
      unless decision
        # Missing private input or a time-dependent policy can leave an active
        # bot without a legal action. Retry that unchanged position briefly,
        # not in every worker frame; a new position is immediately eligible.
        synchronize do
          @empty_bot_retry_key = work[:empty_retry_key]
          @empty_bot_retry_at = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1.0
        end
        return false
      end
      @empty_bot_retry_key = nil
      # The native client may have received another move while this worker was
      # calculating and the UI was covered. Decode that already queued change
      # before checking the planned revision; no additional server polling.
      @transport.dispatch_pending_events
      synchronize do
        return false unless activate_executor
        change = @sync.next_event
        if change&.kind == :closed
          close
          return false
        end
        @dirty = true if change
        return false if closed? || @sync.recovery_pending?
        refresh
        return false unless GameRoomParticipants.same?(@owner, @viewer) && session["__control_epoch"] == @session["__control_epoch"]
        return false if @session["__frozen"] || @session["__aborted"] || !@replay ||
          [@repository.session_id(session), work[:revision]] != [@repository.session_id(@session), revision(@replay)]
        commit(decision.action, decision.actor, lease: lease,
          controller: controlled_actors.include?(decision.actor)).first == :ok
      end
    ensure
      @turn.cancel(lease)
    end
  end

  def commit(selection, actor, controller: false, lease: nil, write_guard: nil, membership: false)
    return [:closed, nil] if closed?
    raise @history_refusal.last if @history_refusal
    action_context = context
    # A roster change is not an advance to the next round. Waiting here can
    # lose the only membership wake-up and start with an absent judge.
    return [:round_pause, nil] if !membership && round_pause_active?(action_context.now)
    @action_context_observer&.call(action_context)
    status, plan = @game.action_for(selection, @replay, actor, context: action_context)
    return [status, nil] unless status == :ok
    unless plan.is_a?(GameRoomGames::ActionPlan) && !plan.events.to_a.empty?
      raise ArgumentError, "a successful game action must return an ActionPlan"
    end
    if plan.events.size > GameRepository::MAX_EVENTS_PER_ACTION || plan.events.any? { |event|
        event['action'].to_s.length > GameRepository::MAX_ACTION_LENGTH ||
        event['value'].to_s.length > GameRepository::MAX_VALUE_LENGTH }
      Log.warning("ELTEN Game Room rejected oversized session action: #{@game.id}") if defined?(Log)
      return [:oversized_session_action, nil]
    end
    return [:busy, nil] if lease && !@turn.submitting(lease, events: plan.events)
    begin
      inserted = @repository.append_events(session: @session,
        sequence: @repository.next_sequence(@session, @replay.accepted_events), events: plan.events,
        recipients: GameRoomParticipants.humans(@room.members), actor: actor, controller: controller,
        **(write_guard ? {write_guard: write_guard} : {}))
      return [:stale_view, nil] if write_guard && !inserted
      raise GameRoomNetworkErrors::UncertainWrite, "Game action was not confirmed" unless inserted && !inserted.empty?
      @turn.submitted(lease, event_ids: inserted.map { |event| @repository.event_id(event) }, rows: inserted) if lease
      @dirty = true
      [:ok, inserted]
    rescue Exception => error
      @turn.submission_failed(lease) if lease
      @dirty = true
      if GameRoomNetworkErrors.history_full?(error)
        remember_history_refusal(error)
      elsif GameRoomNetworkErrors.expected?(error) || GameRoomNetworkErrors.cancelled?(error)
        @sync.failed!(error)
        @execution_group&.defer(recovery_delay)
      end
      raise
    end
  end

  def round_pause_active?(now = nil)
    return false unless @replay && @game.round_pause_seconds(@replay).positive?
    now ||= @clock.public_send(@game.precise_action_clock? ? :now_f : :now, @session)
    @round_pause ||= GameRoomRoundPause.new(@repository)
    @round_pause.active?(game: @game, replay: @replay, session: @session, now: now)
  end

  def update_table_status
    return unless @game_status_changed && GameRoomParticipants.same?(@owner, @viewer)
    desired = @replay.finished? ? "waiting" : "playing"
    return if @table["status"].to_s == desired
    updated = @game_status_changed.call(@table, !@replay.finished?)
    @table = updated if updated.is_a?(Hash)
  end

  def controlled_actors
    @session.fetch("__controllers", {}).select { |_seat, kind| kind == "bot" }.keys
  end

  def reconcile_departed_players
    return false if GameRoomTournamentMarker.present?(@table, @session)
    departed = GameRoomExecutionPolicy.departed_players(game: @game, replay: @replay, session: @session,
      players: @repository.players_for(@session), members: @room&.members, owner: @owner, viewer: @viewer, transport: @transport)
    changed = false
    departed.each do |seat|
      current = @repository.snapshot_for(@session).session
      guard = @repository.control_change_guard(table: @table, game: @game, session: current, player: seat)
      changed = @transport.set_seat_controller(@table_id, session_id: @repository.session_id(@session), seat: seat, bot: true,
        control_guard: guard) || changed
    end
    changed
  end

  def tournament_observation_time
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def reconcile_tournament_presence
    unless @tournament_presence && GameRoomTournamentMarker.present?(@table, @session) &&
        !@replay.finished? && !@session['__aborted'] && @session['__control_ready'] != false &&
        !@sync.recovery_pending? && @room&.members && GameRoomParticipants.same?(@owner, @viewer)
      @presence_clock = nil
      return false
    end
    prior = @session['__tournament_presence']
    if @session['__frozen'] && (!prior || prior['boundary_id'] != @session['__game_boundary'])
      @presence_clock = nil # An unrelated uncertain write owns this pause.
      return false
    end
    active = @game.tournament_active_players(@replay, options: @game.options_from_json(@session['options']))
    absent = active.reject { |person| GameRoomParticipants.includes?(@room.members, person) }
    now = tournament_observation_time
    key = [@session['__id'], @session['__control_epoch'], @session['__game_boundary']]
    @presence_clock = [key, now] unless @presence_clock && @presence_clock.first == key
    elapsed = prior && prior['epoch'] == @session['__control_epoch'] && !prior['absent'].empty? ?
      [[((now - @presence_clock.last) * 1000).floor, 0].max, GameRoomTournamentPresence::LIMIT_MS].min : 0
    changed = absent != (prior ? prior['absent'] : []) || prior && prior['epoch'] != @session['__control_epoch'] && !absent.empty?
    accumulating = absent.any? { |player| !prior || prior['totals_ms'].fetch(player) < GameRoomTournamentPresence::LIMIT_MS }
    return false unless changed || accumulating && elapsed >= GameRoomTournamentPresence::CHECKPOINT_SECONDS * 1000
    context = @tournament_presence.call(@table, @session, @replay, @snapshot.events, decisive: false)
    return false unless context
    totals = GameRoomTournamentPresence.totals_after(@replay.players, prior, elapsed)
    loser = absent.first if context['individual'] && absent.size == 1 &&
      totals.fetch(absent.first) >= GameRoomTournamentPresence::LIMIT_MS && !GameRoomTournamentPresence.ambiguous?(totals.slice(*active))
    mode = tournament_absence_resolution(@replay, loser) if loser
    loser = nil unless mode
    data = GameRoomTournamentPresence.data(session: @session, fixture: context.fetch('fixture'),
      binding_digest: context.fetch('binding_digest'), absent: absent, elapsed_ms: elapsed, loser: loser,
      mode: @replay.players.size > 2 ? mode : nil)
    identity, expected_revision = GameRoomSessionContracts::SessionIdentity.from_row(@session), revision(@replay)
    guard = lambda do |current|
      snapshot = @repository.snapshot_for(current)
      next false unless snapshot && identity == GameRoomSessionContracts::SessionIdentity.from_row(snapshot.session)
      replay = @game.replay(snapshot.session, snapshot.events, @repository)
      next false unless !replay.finished? && expected_revision == revision(replay)
      next false if loser && tournament_absence_resolution(replay, loser) != mode
      fresh = @tournament_presence.call(@table, snapshot.session, replay, snapshot.events, decisive: !loser.nil?)
      fresh == context
    end
    written = @transport.append_tournament_presence(@session, data: data, write_guard: guard)
    @presence_clock = nil
    @dirty = true
    if written
      refresh
      @presence_clock = [[@session['__id'], @session['__control_epoch'], @session['__game_boundary']], tournament_observation_time]
    end
    !!written
  end

  def tournament_absence_resolution(replay, loser)
    options = @game.options_from_json(@session['options'])
    active = @game.tournament_active_players(replay, options: options)
    return nil unless active.include?(loser)
    return 'terminal' if active.size == 2
    continuation = @game.tournament_forfeit_continuation(replay, losing_unit: loser, options: options)
    return 'continue' if continuation == {'status'=>'continue'}
    return nil unless continuation == {'status'=>'cannot_continue'}
    checkpoint = @game.tournament_scored_checkpoint(replay, options: options)
    'terminal' if checkpoint.is_a?(Hash) && %w[scored none].include?(checkpoint['status'])
  end

  def reconcile_membership_action
    return false unless @replay && @room&.members && GameRoomParticipants.same?(@owner, @viewer)
    return false if @replay.finished? || @session['__frozen'] || @session['__aborted'] || @session['__control_ready'] == false
    # Tournament departure uses its return allowance, never ordinary removal.
    return false if @table.key?('tournament_match') || @table.key?('match_ref') ||
      @session.key?('__tournament_match') || @session.key?('tournament_match')
    if (reason = @game.interruption_reason(@replay))
      return @transport.abort_game(@session, reason: reason)
    end
    selection = @game.membership_action(@replay, members: @room.members, table_owner: @owner)
    return false unless selection
    identity = GameRoomSessionContracts::SessionIdentity.from_row(@session)
    expected_revision = revision(@replay)
    attachment = @transport.membership_token(@table_id)
    return false unless attachment
    guard = lambda do |_native|
      @transport.dispatch_pending_events
      current_room = @transport.room_snapshot(@table_id, read_only: true)
      next false unless current_room && current_room[:members] &&
        GameRoomParticipants.same?(current_room[:table]['owner'], @viewer) &&
        attachment == @transport.membership_token(@table_id)
      next false if current_room[:table].key?('tournament_match') || current_room[:table].key?('match_ref')
      current = @repository.snapshot_for(@session)
      next false unless current && identity == GameRoomSessionContracts::SessionIdentity.from_row(current.session) &&
        !current.session['__frozen'] && !current.session['__aborted'] && current.session['__control_ready'] != false
      replay = @game.replay(current.session, current.events, @repository)
      next false unless expected_revision == revision(replay)
      fresh = @game.membership_action(replay, members: current_room[:members], table_owner: @viewer)
      fresh && fresh.to_h == selection.to_h
    end
    status, = commit(selection, @replay.players.first, controller: true, write_guard: guard, membership: true)
    status == :ok
  end

  def revision(replay)
    GameRoomSessionContracts::EventRevision.from_legacy(@repository.events_revision(replay.accepted_events))
  end

  def copy(value)
    GameRoomSnapshot.copy(value)
  end
end
