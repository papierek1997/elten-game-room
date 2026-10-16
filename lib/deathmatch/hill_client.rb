require_relative 'hill'

module GameRoomDeathmatch
  module HillClient
    private

    def synchronize_hill(replay)
      return unless @engine && @engine.respond_to?(:hill)
      unless @game.hill?(replay.state)
        @engine.hill = nil
        return
      end
      identity = [replay.state[:reward_match], @game.activity_roster(replay)]
      if !@engine.hill || @hill_identity != identity
        @engine.hill = Hill.new(replay.state[:hill_scores])
        @hill_identity = identity
      end
      @engine.hill.scores.each_index do |seat|
        @engine.hill.scores[seat] = [@engine.hill.scores[seat], replay.state[:hill_scores][seat]].max
      end
    end

    def hill_context
      return {} unless host? && @engine && @engine.respond_to?(:hill) && @engine.hill && @replay
      day = Progression.day(GameRoomClock.now) if @progression && !@private_table.nil?
      {'deathmatch_hill' => @game.hill_value(@replay, @engine.hill.scores, day: day, private_table: @private_table)}
    rescue GameRoomNetworkErrors::ClockUnavailable
      {'deathmatch_hill' => @game.hill_value(@replay, @engine.hill.scores)}
    end

    def advance_hill(dt)
      return unless @engine && @engine.respond_to?(:hill) && @engine.hill
      @engine.hill.step([dt, Engine::MAX_DT].min, @engine.players, @replay.state[:active])
    end

    def hill_finished_pending?
      @engine && @engine.respond_to?(:hill) && @engine.hill && @engine.hill.scores.any? { |score| score >= Hill::LIMIT }
    end
  end
end
