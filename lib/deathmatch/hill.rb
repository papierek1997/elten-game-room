module GameRoomDeathmatch
  class Hill
    LIMIT = 120
    MAP_ID = 'power_hill_courtyard'.freeze
    BOUNDS = [14.5, 14.5, 24.5, 24.5].freeze
    CENTER = [19.5, 19.5].freeze
    attr_reader :scores, :occupant

    def initialize(scores)
      @scores, @fraction, @occupant = scores.dup, 0.0, nil
    end

    def self.inside?(player)
      player.health > 0 && player.x >= BOUNDS[0] && player.x < BOUNDS[2] &&
        player.y >= BOUNDS[1] && player.y < BOUNDS[3]
    end

    def step(dt, players, active)
      return if @scores.any? { |score| score >= LIMIT }
      inside = players.each_index.select { |seat| active[seat] && self.class.inside?(players[seat]) }
      occupant = inside.one? ? inside.first : nil
      @fraction = 0.0 if @occupant != occupant
      @occupant = occupant
      return unless occupant
      @fraction += dt
      points = (@fraction + 1e-9).floor
      @fraction -= points
      @scores[occupant] = [@scores[occupant] + points, LIMIT].min
    end
  end
end
