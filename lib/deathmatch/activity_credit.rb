module GameRoomDeathmatch
  # A minute requires combat involvement or sustained, varied movement.
  # Turning/mouse motion, shooting at a wall and one held movement key do not
  # qualify by themselves. This is an AFK filter, not tamper-proof anti-cheat.
  class ActivityCredit
    def initialize
      @elapsed = 0.0
      @seats = Array.new(8) { fresh }
    end

    def combat(source, victim, damage)
      return unless damage > 0 && source != victim
      [source, victim].each { |seat| @seats[seat][:combat] = true if seat.is_a?(Integer) && seat.between?(0, 7) }
    end

    def replace_seat(seat)
      @seats[seat] = fresh
    end

    def advance(dt, players, inputs)
      @elapsed += dt
      players.each_with_index do |player, seat|
        row = @seats[seat]
        position = [player.x, player.y]
        previous = row[:position]
        row[:position] = position
        next unless previous && player.health > 0
        distance = Math.hypot(player.x - previous[0], player.y - previous[1])
        next unless distance > 0 && distance <= dt * 40 + 0.1
        row[:distance] += distance
        row[:seconds] += dt
        vector = inputs.fetch(seat, {}).values_at(:forward, :strafe).map { |axis| axis.to_f <=> 0 }
        row[:directions][vector] = true unless vector == [0, 0]
        row[:cells][[player.x.div(2), player.y.div(2)]] = true if row[:cells].length < 8
      end
      return [] if @elapsed + 1e-9 < 60.0
      eligible = @seats.each_index.select do |seat|
        row = @seats[seat]
        row[:combat] || row[:seconds] >= 10 && row[:distance] >= 12 && row[:directions].length >= 2 && row[:cells].length >= 3
      end
      @elapsed %= 60.0
      @seats = Array.new(8) { fresh }
      eligible
    end

    private

    def fresh
      {position: nil, combat: false, seconds: 0.0, distance: 0.0, directions: {}, cells: {}}
    end
  end
end
