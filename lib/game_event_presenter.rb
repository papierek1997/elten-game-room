require_relative 'game_event_presentation'
require_relative 'presentation_replay'
require_relative 'game_background_policy'
require_relative 'game_sounds'
require_relative 'game_snapshot'
require_relative 'game_turn_history'
require_relative 'table_activity_repository'

# UI-owned presentation state shared by visible and covered sessions. The
# worker hands over copied replays; this object never touches a form or input.
class GameRoomEventPresenter
  attr_accessor :event_presentation, :last_seen_event_id, :last_seen_activity_id,
    :spoken_timer_announcements, :decision_presentation_started
  attr_reader :presentation_session_id

  def initialize(game:, repository:, program:, viewer:, client:, surface_state:,
    clock:, covered:, speech:, trace:, session_changed:)
    @game, @repository, @program, @viewer = game, repository, program, viewer
    @client, @surface_state, @clock, @covered = client, surface_state, clock, covered
    @speech, @trace = speech, trace
    @session_changed = session_changed
    @turn_history, @spoken_timer_announcements = GameRoomTurnHistory.new, {}
  end

  def process_table_activity(entries, viewer:, text:)
    newest_id, fresh = TableActivityRepository.after_cursor(entries, @last_seen_activity_id)
    fresh.each do |entry|
      next if entry.kind == 'chat' && GameRoomParticipants.same?(entry.actor, viewer)
      GameRoomSounds.table_activity(@program.call, entry, viewer: viewer)
      message = text.call(entry)
      @speech.call(message) unless message.to_s.empty?
    end
    @last_seen_activity_id = newest_id
    !fresh.empty?
  end

  def event_presentation_busy?
    @event_presentation != nil && @event_presentation.busy?
  end

  def prepare_presentation_session(session, background: false)
    id = (session["__id"] || session["id"]).to_i
    # Native IDs are random, not an ordering clock. A suspended foreground
    # replay may still refer to a match already replaced by the background UI.
    @retired_presentation_sessions ||= {}
    return false if @retired_presentation_sessions[id]
    return true if @presentation_session_id == id
    if @presentation_session_id
      @retired_presentation_sessions[@presentation_session_id] = true
      @event_presentation&.close
      @event_presentation = nil
      @last_seen_event_id = background ? 0 : nil
      @turn_history = GameRoomTurnHistory.new
      @spoken_timer_announcements = {}
      @session_changed.call
    end
    @presentation_session_id = id
    @source_event_id = @source_control_sequence = nil
    @decision_presentation_started = false
    @required_decision_key = @decision_replay = @decision_boundary = nil
    @decision_pending = false
    true
  end

  # Never finish a queued decision (or a speech tail) for an aborted game.
  # Retain the cursor so a subsequent rematch can start normally in background.
  def cancel_presentation(session = nil)
    return if session && !prepare_presentation_session(session, background: true)
    @retired_presentation_sessions[@presentation_session_id] = true if @presentation_session_id
    @event_presentation&.close
    @event_presentation = @decision_replay = @decision_boundary = nil
    @decision_pending = false
  end

  # UI and worker can read the same native log at different instants. Compare
  # ordered source IDs, not accepted counts: a rejected action is still durable.
  # Control has its own durable order, and can advance without a move.
  def older_game_snapshot?(session, events)
    id = (session['__id'] || session['id']).to_i
    return true if @retired_presentation_sessions&.key?(id)
    return false unless @source_event_id && @presentation_session_id == id
    source_event_id(events) < @source_event_id || session['__presentation_control_sequence'].to_i < @source_control_sequence
  end

  private def source_event_id(events)
    last = events.last
    last ? @repository.call.event_id(last).to_i : 0
  end

  private def accept_presentation_source?(session, events, background:)
    return false unless prepare_presentation_session(session, background: background)
    return false if older_game_snapshot?(session, events)
    @source_event_id = source_event_id(events)
    @source_control_sequence = session['__presentation_control_sequence'].to_i
    true
  end

  def process_new_events(replay, signal_received_at: nil, session:, background: false, timer_now: nil, source_events: replay.accepted_events)
    return unless accept_presentation_source?(session, source_events, background: background)
    update_game_background_music(replay)
    @presentation_session = session
    accepted = replay.accepted_events
    newest_id = source_event_id(accepted)
    return present_reconstructed_events(replay, newest_id, session, timer_now) if @last_seen_event_id == nil

    new_events = unseen_events(accepted, newest_id)
    event_replays = event_replays_for(replay, new_events, session: session)
    # Reconnection can deliver several already completed turns together.
    # Alert only for a decision still pending in the latest state, once per
    # batch; a delayed sound sequence must not announce an obsolete turn.
    decision_key = @game.call.required_decision_key(replay, @viewer.call)
    decision_new = !@decision_presentation_started || decision_key != @required_decision_key || event_replays.values.any? do |before, after|
      decision_key && @game.call.required_decision_key(after, @viewer.call) == decision_key &&
        @game.call.required_decision_key(before, @viewer.call) != decision_key
    end
    # A native seat change can alter the pending decision without a new game
    # event. Retain a still-pending alert, but use the latest owned replay when
    # the existing sequence finishes, not the controller captured by its start.
    @decision_pending = decision_key && (decision_new || @decision_pending)
    @required_decision_key = GameRoomSnapshot.copy(decision_key)
    @decision_replay = replay
    @decision_presentation_started = true
    decision_boundary = @decision_boundary = [@presentation_session_id, newest_id]
    present_decision = lambda do
      if @decision_pending && decision_boundary == @decision_boundary
        @decision_pending = false
        present_required_decision(nil, @decision_replay)
      end
    end
    game = @game.call
    serial = game.respond_to?(:serial_event_presentation?) && game.serial_event_presentation?
    if !new_events.empty? && serial
      first_before = event_replays[@repository.call.event_id(new_events.first)]&.first
      @event_presentation ||= GameRoomEventPresentation.new(clock: -> { @clock.call }, initial_replay: first_before)
    end
    new_events.each do |event|
      event_id = @repository.call.event_id(event)

      before_replay, after_replay = event_replays.fetch(event_id, [nil, replay])
      turn_entry = remember_turn_transition(before_replay, after_replay, event_id)
      stages = game.event_presentation_stages(event, @repository.call, before_replay, after_replay, @viewer.call) if game.respond_to?(:event_presentation_stages)
      @event_presentation ||= GameRoomEventPresentation.new(clock: -> { @clock.call }, initial_replay: before_replay) if stages
      if @event_presentation != nil
        finish = -> do
          present_decision.call if event_id == newest_id
          # Preserve earlier historical transitions, but the last pending turn
          # must follow a control-only roster refresh at the same event boundary.
          turn_replay = event_id == newest_id && decision_boundary == @decision_boundary ? @decision_replay : after_replay
          present_turn_transition(turn_entry, turn_replay)
          present_game_result(after_replay, signal_received_at) if event_id == newest_id
        end
        if stages
          stages.each_with_index do |stage, index|
            last = index == stages.length - 1
            @event_presentation.enqueue(replay: after_replay,
              defer_replay: after_replay.finished? || stage[:defer_replay], delay: stage.fetch(:delay, 0.0),
              wait_for_sounds: stage.fetch(:wait_for_sounds, false),
              start: -> { present_game_event(event, before_replay, after_replay, after_replay, signal_received_at,
                stage: stage, notify_client: index.zero?, include_result: last) }, finish: last ? finish : nil)
          end
        else
          @event_presentation.enqueue(replay: after_replay, defer_replay: after_replay.finished?, wait_for_sounds: serial,
            start: -> { present_game_event(event, before_replay, after_replay, after_replay, signal_received_at) }, finish: finish)
        end
      else
        present_game_event(event, before_replay, after_replay, replay, signal_received_at)
        present_turn_transition(turn_entry, after_replay)
      end
    end
    merge_turn_history!(replay)
    if newest_id > @last_seen_event_id
      present_game_result(replay, signal_received_at) if @event_presentation == nil
    end
    @last_seen_event_id = [@last_seen_event_id, newest_id].max
    present_decision.call if @event_presentation == nil || new_events.empty? && !event_presentation_busy?
    @event_presentation&.advance
  end

  # Native projection orders by durable ID; reducers preserve this order even
  # across rejected actions. Only skip the event scan, never seat changes or timers.
  private def unseen_events(accepted, newest_id)
    return [] if newest_id <= @last_seen_event_id
    first = accepted.bsearch_index { |event| @repository.call.event_id(event) > @last_seen_event_id }
    accepted[first..]
  end

  private def update_game_background_music(replay)
    program = @program.call
    if program&.respond_to?(:background_music)
      game = @game.call
      program.background_music.game(self, replay, game_id: game.id, output: GameRoomSoundOutput.current(program),
        background_allowed: game.room_background_music?(replay))
    end
  end

  def present_reconstructed_events(replay, newest_id, session, timer_now)
    @last_seen_event_id = newest_id
    seed_reconstructed_timers(replay, now: timer_now) unless timer_now == nil
    presentation_replay.remember(session, replay)
    present_initial_decision(replay)
    nil
  end

  def present_game_event(event, before_replay, after_replay, description_replay, signal_received_at,
    stage: nil, notify_client: true, include_result: true)
    if notify_client
      announce = @speech if stage&.[](:wait_for_client)
      client_playback = @client.call&.event(event, before_replay, after_replay, @viewer.call, @repository.call, &announce)
    end
    sounds = begin
      cues = GameRoomSounds.event_cue(
        game: @game.call, event: event, before_replay: before_replay, after_replay: after_replay,
        repository: @repository.call, viewer: @viewer.call, history: stage&.[](:history), include_result: include_result
      )
      position = GameRoomSpatialSound.event_position(@program.call, @game.call, event, before_replay, after_replay,
        @repository.call, @viewer.call, @presentation_session, history: stage&.[](:history)) if cues
      Array(cues).map do |cue|
        spatial = GameRoomSpatialSound.cue_position(cue, position)
        # Keep ordinary centred playback on its original two-argument path.
        spatial ? GameRoomSounds.play(@program.call, cue, spatial: spatial) :
          GameRoomSounds.play(@program.call, cue)
      end
    rescue StandardError => error
      Log.warning("ELTEN Game Room event sound failed: #{error.class}: #{error.message}") if defined?(Log)
      []
    end
    descriptions = normalize_event_descriptions(
      stage ? stage.fetch(:descriptions) : @game.call.describe_event_for_display(event, @repository.call, description_replay, @viewer.call, surface_state: @surface_state.call)
    )
    descriptions = [] if @client.call&.respond_to?(:presents_game_event?) && @client.call.presents_game_event?(event)
    # The result remains in canonical history, but the common result presenter
    # owns its automatic announcement (also after serialized sound playback).
    result = @game.call.result_text(after_replay) if after_replay != nil
    descriptions = descriptions.reject { |text| GameRoomContent.utf8(text) == GameRoomContent.utf8(result) } if result != nil
    tail = @game.call.event_speech_tail_sound(event: event, before_replay: before_replay,
      after_replay: after_replay, viewer: @viewer.call)
    if tail && !descriptions.empty?
      @trace.call('speech_queued', signal_received_at,
        details: "event_id=#{@repository.call.event_id(event)} items=#{descriptions.length} tail=#{tail}")
      present_speech_with_tail(descriptions, tail)
      descriptions = []
    end
    descriptions.each_with_index do |description, index|
      @trace.call("speech_queued", signal_received_at,
        details: "event_id=#{@repository.call.event_id(event)} item=#{index + 1}/#{descriptions.length}")
      @speech.call(description)
    end
    # Opt-in stages may put a client's transient audio ahead of ordinary
    # history/turn speech. The same bounded UI queue owns their completion.
    sounds << client_playback if stage&.[](:wait_for_client) && client_playback.respond_to?(:finished?)
    sounds
  end

  def present_speech_with_tail(descriptions, asset)
    program, session = @program.call, @presentation_session_id
    if !GameRoomBackgroundPolicy.speech?(program, covered: @covered.call)
      GameRoomSounds.play(program, asset)
      return
    end
    output, runtime = GameRoomSoundOutput.current(program), program.class.app_runtime
    tail = EltenAPI::Speech::SpeechCommands::CustomCommand.new do
      next if @retired_presentation_sessions&.key?(session)
      next unless output && @presentation_session_id == session && GameRoomSoundOutput.current(program).equal?(output)
      Programs.with_runtime(runtime) { GameRoomSounds.play(program, asset) }
    end
    @speech.call(EltenAPI::Speech::SpeechSequence.new(descriptions.join("\n"), tail))
  end

  def present_turn_transition(turn_entry, replay)
    return if turn_entry == nil

    message = @game.call.turn_announcement(replay, @viewer.call)
    @speech.call(message) if !message.to_s.empty?
  end

  def present_initial_decision(replay)
    return if @decision_presentation_started
    @decision_presentation_started = true
    @required_decision_key = GameRoomSnapshot.copy(@game.call.required_decision_key(replay, @viewer.call))
    @decision_replay = replay
    @decision_pending = false
    present_required_decision(nil, replay)
  end

  def present_required_decision(before_replay, after_replay)
    return unless @game.call.respond_to?(:required_decision_key)
    return unless GameRoomParticipants.includes?(after_replay.players, @viewer.call)
    key = @game.call.required_decision_key(after_replay, @viewer.call)
    return if key == nil || key == @game.call.required_decision_key(before_replay, @viewer.call)
    return unless GameRoomBackgroundPolicy.turn_sound?(@program.call, covered: @covered.call)
    GameRoomSounds.play(@program.call, "ding")
  end

  def present_game_result(replay, signal_received_at)
    return if @client.call&.respond_to?(:presents_game_result?) && @client.call.presents_game_result?(replay)
    result = @game.call.result_text(replay)
    return if result == nil

    @trace.call("result_speech_queued", signal_received_at)
    @speech.call(result)
  end

  def event_replays_for(replay, new_events, session:)
    presentation_replay.transitions(session, replay, new_events)
  rescue StandardError => error
    @presentation_replay = nil
    Log.warning("ELTEN Game Room could not reconstruct sound events: #{error.class}: #{error.message}; #{Array(error.backtrace).first}") if defined?(Log)
    {}
  end

  def presentation_replay
    @presentation_replay ||= GameRoomPresentationReplay.new(@game.call.build_presentation_game, @repository.call)
  end

  def remember_turn_transition(before_replay, after_replay, event_id)
    entry = @game.call.turn_transition_history_entry(
      before_replay,
      after_replay,
      event_id: event_id
    )
    @turn_history.record(entry)
    entry
  rescue StandardError => error
    Log.warning("ELTEN Game Room turn transition failed: #{error.class}: #{error.message}") if defined?(Log)
    nil
  end

  def merge_turn_history!(replay)
    replay.history = @turn_history.render(replay.history) if replay
    replay
  end

  def normalize_event_descriptions(description)
    Array(description).compact.map(&:to_s).reject(&:empty?)
  end

  def seed_reconstructed_timers(replay, now:)
    @game.call.timer_announcements(replay, @viewer.call, now: now).to_a.each do |announcement|
      key, _message, _sound, policy = announcement.to_a
      @spoken_timer_announcements[key.to_s] = true if policy == :skip_on_reconstruction && !key.to_s.empty?
    end
  end

  # A suspended form ticks before consuming its wake-up. Its timer must not
  # claim a key already belonging to the next question or the next game.
  def announce_due_timers(replay, now:, session: nil)
    if session && @presentation_session_id
      return if session['__aborted'] || @retired_presentation_sessions[@presentation_session_id]
      return if (session['__id'] || session['id']).to_i != @presentation_session_id
      return if session['__presentation_control_sequence'].to_i < @source_control_sequence.to_i
      return if @last_seen_event_id.to_i > 0 && source_event_id(replay.accepted_events) < @last_seen_event_id
    end
    @game.call.timer_announcements(replay, @viewer.call, now: now).to_a.each do |announcement|
      key, message, sound = announcement.to_a
      next if key.to_s.empty? || (message.to_s.empty? && sound.to_s.empty?) || @spoken_timer_announcements[key.to_s]

      @spoken_timer_announcements[key.to_s] = true
      GameRoomSounds.play(@program.call, sound) unless sound.to_s.empty?
      @speech.call(message.to_s) unless message.to_s.empty?
    end
  rescue StandardError => error
    Log.warning("ELTEN Game Room timer announcement failed: #{error.class}: #{error.message}") if defined?(Log)
  end
end
