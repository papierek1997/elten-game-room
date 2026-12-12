require_relative 'game_participants'
require_relative 'game_teams'
require_relative 'participant_decision_events'
require_relative 'game_snapshot'
require_relative 'game_replay_cache'
require_relative 'game_room_localization'
require 'digest'

# A place in the match keeps its cards/score/team when its occupant changes.
# The stored log is immutable: the adapter maps actors by their place at the
# time of the event, not by their current username. This also supports swaps.
# Reuse each game's archive remapping contract instead of replacing arbitrary
# strings in its state (a username could also be a card, colour or word).
module GameRoomParticipantReplay
  class Repository
    def initialize(source, players)
      @source, @players = source, players
    end

    def players_for(_session); @players; end
    def actor_of(event, _session = nil); event.fetch('__replay_actor'); end
    def event_id(event); @source.event_id(event); end
    # Account records are personal, unlike a seat's score. Consult the same
    # authenticated source row used by the projection, not its new occupant.
    def original_actor_of(event); event.fetch('__original_replay_actor'); end
  end

  # Used only with an authenticated public EventLog. The adapter exposes the
  # already verified actor, never the current occupant as the original author.
  class PublicRepository < Repository
    def replay_authentication_identity
      [method(:actor_of), method(:event_id), @source.method(:event_id)]
    end
  end
  Projection = Data.define(:source, :key, :input, :rows, :repository)

  def self.roster_at(session, event_id = Float::INFINITY)
    changes = session.fetch('__seat_changes', [])
    change = changes.reverse_each.find { |row| row.fetch('id') < event_id }
    change ? change.fetch('players') : session.fetch('__initial_players', session.fetch('__players'))
  end

  # Prepended to game subclasses, including subclasses of CardGame/TileGame.
  # Removing the metadata in the delegated session makes nested wrappers inert.
  def replay(session, events, repository)
    changes = session.fetch('__seat_changes', [])
    return super if changes.empty?

    participants = repository.players_for(session)
    plain = session.reject { |key, _| %w[__seat_changes __initial_players].include?(key) }
    if replay_participant_transitions?
      plain['__replay_participant_transitions'] = seat_transitions(session.fetch('__initial_players'), changes)
    end
    # Interpret every original row once for this read. Historical rendering
    # must agree with the same resolved actor that built the current game,
    # even if a reconnect changed the interpretation of unchanged raw bytes.
    key = historical_session_key(session)
    projection = public_seat_projection(session, events, repository, key)
    facts = projection ? projection.input.records : events.map { |event| [event, repository.event_id(event), repository.actor_of(event, session)] }
    initial = session.fetch('__initial_players')
    build = lambda do |roster, prefix|
      adapted = prefix.map { |fact| map_seat_event(session, roster, fact) }
      super(project_seat_roster(plain, initial, roster), adapted, Repository.new(repository, roster))
    end
    result = if projection
      super(project_seat_roster(plain, initial, participants), projection.rows, projection.repository)
    else
      build.call(participants, facts)
    end

    # A corrected earlier event must invalidate its historical presentation,
    # even if the event count and final ID did not change. Keep fingerprints,
    # not references to mutable input hashes. The game owns its model cache.
    language = GameRoomLocalization.cache_token
    cache = @participant_history_cache
    sealed = !projection.nil?
    cache = {key: key, language: language, sealed: sealed, segments: {}} unless key && cache && cache[:key] == key &&
      cache[:language].equal?(language) && cache[:sealed] == sealed
    @participant_history_cache = key && cache
    parts = []
    lower = -1
    roster = session.fetch('__initial_players')
    changes.each do |change|
      upper = change.fetch('id')
      if projection
        count = facts.bsearch_index { |fact| fact[1] >= upper } || facts.size
        signature = projection.input.signature(count)
      else
        prefix = facts.take_while { |_event, event_id, _actor| event_id < upper }
        signature = Digest::SHA256.digest(Marshal.dump(prefix))
      end
      segment_key = [lower, upper]
      segment = cache[:segments][segment_key]
      unless segment && segment[:signature] == signature
        prefix = facts.take(count) if projection
        entries = build.call(roster, prefix).history.select do |entry|
          # The prefix contains no game action at upper. The reducer can
          # still emit a closing notice at the seat change itself, e.g. a
          # cancelled duel. It belongs to the outgoing roster, exactly once.
          entry.event_id.to_i > lower && entry.event_id.to_i <= upper
        end
        entries = sealed ? GameRoomSnapshot::HistoryLog.append([], entries) : entries.freeze
        segment = cache[:segments][segment_key] = {signature: signature, entries: entries}
      end
      parts << segment[:entries]
      lower, roster = upper, change.fetch('players')
    end
    result.history = join_seat_history(result.history, parts, after: lower, cache: cache, sealed: sealed)
    GameRoomParticipantDecisionEvents.attach(result, result.accepted_events)
    result.accepted_events = if projection && result.accepted_events.equal?(projection.rows)
      events
    elsif projection
      result.accepted_events.map { |row| events.row_for(row['__id'] || row.fetch('id')) }
    else
      originals = facts.to_h { |event, event_id, _actor| [event_id, event] }
      result.accepted_events.map { |event| originals.fetch(repository.event_id(event)) }
    end
    result
  end

  private

  def seat_transitions(previous, changes)
    changes.map do |change|
      following = change.fetch('players')
      seats = previous.each_index.select { |seat| !GameRoomParticipants.same?(previous[seat], following[seat]) }
      previous = following
      change.slice('id', 'game_time').merge('seats' => seats)
    end
  end

  def project_seat_roster(plain, initial, roster)
    projected = plain.merge('__players' => roster)
    unless initial == roster
      projected['options'] = GameRoomTeams.remap_option_players(plain['options']) do |name|
        seat = initial.index { |original| GameRoomParticipants.same?(original, name) }
        seat ? roster.fetch(seat) : name
      end
    end
    projected
  end

  def join_seat_history(current, parts, after:, cache:, sealed:)
    unless sealed && current.instance_of?(GameRoomSnapshot::HistoryLog) && current.frozen?
      return parts.flat_map { |entries| GameRoomSnapshot.copy(entries.to_a) } +
        current.select { |entry| entry.event_id.to_i > after }
    end
    previous = cache[:joined]
    return previous[:history] if previous && previous[:current].equal?(current) && previous[:parts].size == parts.size &&
      parts.each_index.all? { |i| previous[:parts][i].equal?(parts[i]) }
    joined = GameRoomSnapshot::HistoryLog.with_seat_history(parts, current, after: after)
    cache[:joined] = if joined.retained_bytes <= GameRoomReplayCache::MAX_BYTES
      {current: current, parts: parts, history: joined}
    end
    joined
  end

  def map_seat_event(session, roster, fact)
    event, event_id, verified_actor = fact
    previous = GameRoomParticipantReplay.roster_at(session, event_id)
    mapping = previous.each_with_index.to_h { |player, index| [player.downcase, roster.fetch(index)] }
    actor = mapping.fetch(verified_actor.to_s.downcase, '')
    event.merge('__replay_actor' => actor, '__original_replay_actor' => verified_actor, 'actor' => actor,
      'value' => restored_event_value(event, mapping))
  end

  def public_seat_projection(session, events, repository, session_key)
    unless session_key && respond_to?(:incremental_public_seat_replay?, true) && incremental_public_seat_replay? &&
        !session['__private_cards'] && repository.respond_to?(:native_event_log?) && repository.native_event_log?(events) &&
        repository.respond_to?(:replay_authentication_identity) && events.retained_bytes <= GameRoomReplayCache::MAX_BYTES
      @public_seat_projection = nil
      return
    end
    key = [session_key, method(:restored_event_value), GameRoomLocalization.cache_token]
    prior = @public_seat_projection
    prior = nil unless prior && prior.source.equal?(repository) && prior.key == key
    input = GameRoomReplayCache::Input.new(session.reject { |k, _| k == '__game_revision' }, events, repository,
      previous: prior&.input, public_input: true)
    return @public_seat_projection = nil unless input.retain_public_input?
    prior = nil unless prior && prior.input.players == input.players
    prefix = prior && prior.rows.size <= events.size && prior.input.signature == input.signature(prior.rows.size)
    rows = if prefix && events.size == prior.rows.size
      prior.rows
    else
      previous = prior.rows if prefix
      owned_players = input.players.map { |name| name.dup.freeze }.freeze
      suffix = input.records.drop(previous&.size || 0).map { |fact| map_seat_event(input.session, owned_players, fact) }
      previous ? GameRoomSnapshot::Log.append_owned(previous, suffix) : GameRoomSnapshot::Log.from_owned(suffix)
    end
    return @public_seat_projection = nil unless input.retain_public_input?(additional_bytes: rows.retained_bytes)
    @public_seat_projection = Projection.new(repository, key, input, rows, prior&.repository || PublicRepository.new(repository, owned_players))
  rescue GameRoomReplayCache::Input::UnserializableContext
    @public_seat_projection = nil
  end

  def historical_session_key(session)
    Digest::SHA256.digest(Marshal.dump(session.reject { |key, _| key == '__game_revision' }))
  rescue TypeError
    # An offline adapter can attach a local object. It can still replay, but
    # cannot prove that a segment prepared by a previous call is reusable.
    nil
  end
end
