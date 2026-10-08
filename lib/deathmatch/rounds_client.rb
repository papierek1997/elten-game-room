require_relative '../game_room_localization'

module GameRoomDeathmatch
  using GameRoomLocalization::Translations
  module RoundsClient
    ROUND_PAUSE = 10.0

    private

    def synchronize_round(replay)
      number = replay.state[:round]
      unless @round_initialized
        @initial_round_pending = number == 1 && replay.state[:kill_sequence].zero?
        @round_initialized = true
      end
      @initial_round_pending = false unless number == 1 && replay.state[:kill_sequence].zero?
      if number != @round_number
        if @round_number
          @engine = @snapshot = nil
          @pending_kills.clear
          @generation += 1 if host?
          reset_fire_schedule
          invalidate_input
          @input_sequences.clear
          @event_sequences.clear
          @audio.reset
          @audio_floor = @remote_paused = @doors_map = nil
          @connection_started = @clock.call
          @next_send = 0.0
        end
        @round_number = number
        @round_restart_at = nil
      end
      if replay.state[:round_phase] == :intermission
        @round_restart_at ||= @clock.call + ROUND_PAUSE
      else
        @round_restart_at = nil
      end
    end

    def round_context
      result = {'deathmatch_round_end' => nil, 'deathmatch_round_start' => nil}
      return result unless host? && @replay && @round_number && !@replay.finished? && @pending_kills.empty?
      state = @replay.state
      if state[:round_phase] == :playing && state[:lives].count(&:positive?) <= 1
        result['deathmatch_round_end'] = "#{state[:round]}:#{state[:kill_sequence]}"
      elsif @round_restart_at && @clock.call >= @round_restart_at
        result['deathmatch_round_start'] = "#{state[:round] + 1}:#{state[:kill_sequence]}"
      end
      result
    end

    def announce_initial_round(now)
      return unless @initial_round_pending && (host? ? host_ready? : fresh_snapshot?(now))
      @initial_round_pending = false
      announce_progress(GameRoomContent.utf8(_('Round %{round} started. Everyone has 3 lives.')) % {round: 1}, interrupt: false)
    end

    def round_paused?
      @replay.state[:round_phase] == :intermission
    end

    def round_snapshot(snapshot)
      return snapshot unless snapshot && @replay
      lives = @replay.state[:lives]
      absent = ->(seat) { !@game.active_seat?(@replay.state, seat) || (lives && lives[seat].zero?) }
      rows = snapshot['p'].each_with_index.map do |row, seat|
        absent.call(seat) ? row.dup.tap { |copy| copy[3] = 0 } : row
      end
      effects = snapshot['fx'].reject do |effect|
        (!@game.active_seat?(@replay.state, effect[2]) && Engine.character_effect?(effect)) ||
          (effect[1] == 'spawn' && absent.call(effect[2]))
      end
      snapshot.merge('p' => rows, 'fx' => effects)
    end

    def roster_identity
      names = @players.map { |name| name.to_s.downcase }.join("\0")
      names += "\0round:#{@round_number}" if @round_number
      names += "\0seats:#{@replay.state[:seat_revision]}:#{@replay.state[:score_reset_revision]}" if @replay.state[:seat_revision]
      Digest::SHA256.hexdigest(names)[0, 12]
    end
  end
end
