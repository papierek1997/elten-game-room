require_relative 'training_bot'

module GameRoomDeathmatch
  module SeatJoining
    private

    def build_bot(seat)
      level = BotLevels.for_participant(@replay.state[:options], @players[seat])
      seed = @match.to_i(16) * Client::MAX_PLAYERS + seat
      return TrainingBot.new(seat, human_seats: human_bot_targets, seed: seed) if level == 'training'
      Bot.new(seat, level: level, seed: seed)
    end

    def human_bot_targets
      @players.each_index.reject { |seat| bot_seat?(@players[seat]) }
    end

    def synchronize_seats(replay)
      revision = [replay.state[:seat_revision], replay.state[:score_reset_revision]]
      changed = @seat_revision && @seat_revision != revision
      @seat_revision = revision
      return false unless changed
      reset_fire_schedule
      invalidate_input
      clear_loot(reset_sequence: true)
      @input_sequences.clear
      @event_sequences.clear
      unless host?
        @snapshot = nil if @players != replay.players
        @snapshot_at = nil
      end
      @next_send = 0.0
      @connection_started = @clock.call
      true
    end

    def configure_engine_seats(replay)
      if replay.state[:professions] && @engine.respond_to?(:configure_professions)
        @engine.configure_professions(replay.state[:professions], entries: replay.state[:profession_entries])
      end
      @engine.configure_seats(replay.state) if replay.state[:active]
      @engine.configure_lives(replay.state[:lives], replay.state[:deaths]) if @round_number
      @engine.assign_teams(@teams) if @engine.respond_to?(:assign_teams)
      @bots.delete_if { |seat, _| !bot_seat?(@players[seat]) || !@game.active_seat?(replay.state, seat) }
      @players.each_index do |seat|
        @bots[seat] ||= @bot_factory.call(seat) if bot_seat?(@players[seat]) && @game.active_seat?(replay.state, seat)
      end
      humans = human_bot_targets
      @bots.each_value { |bot| bot.human_seats = humans if bot.is_a?(TrainingBot) }
      @players.each_index { |seat| @engine.health_override(seat, @bots[seat].respond_to?(:health) ? @bots[seat].health : nil) } if @engine.respond_to?(:health_override)
    end
  end
end
