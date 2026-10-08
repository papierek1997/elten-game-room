require_relative 'professions'
require_relative 'loot_cells'

module GameRoomDeathmatch
  class Presents
    RESPAWN_TIME = 30.0
    MAX_SLOTS = 128
    CODE_WIDTH = 5
    Item = Struct.new(:x, :y, :kind, :weapon_id, :active, :ready_at)

    attr_reader :slots
    attr_accessor :professions

    def self.count(map)
      raw = map&.respond_to?(:data) ? map.data[:loot_header] : nil
      return 0 if raw.nil?
      raise ArgumentError, 'invalid map loot count' unless raw.is_a?(String) && raw.match?(/\A[0-9]+\z/) && raw.to_i.between?(0, MAX_SLOTS)
      raw.to_i
    end

    def initialize(map, random: Random.new)
      @map, @random, @time = map, random, 0.0
      @slots = Array.new(self.class.count(map)) { Item.new(0, 0, 1, 1, false, RESPAWN_TIME) }
    end

    def advance(dt)
      raise ArgumentError, 'invalid loot time step' unless dt.is_a?(Numeric) && dt.real? && dt.finite? && dt >= 0
      @time += dt
      @slots.each_index.select do |index|
        item = @slots[index]
        next false if item.active || @time <= item.ready_at + 0.000000001
        item.x, item.y = cells.fetch(@random.rand(cells.length))
        item.kind = @random.rand(2) + 1
        item.weapon_id = item.kind == 1 ? 1 : @random.rand(12)
        if @professions && item.kind == 2
          item.kind, item.weapon_id = 3, @random.rand(36)
        end
        item.active = true
      end
    end

    def collect(players)
      living = players.each_index.select { |index| players[index].health > 0 }
      @slots.each_with_index.filter_map do |item, index|
        next unless item.active
        seat = living.find do |index|
          player = players[index]
          dx, dy = player.x - item.x, player.y - item.y
          dx.abs < 2.0 && dy.abs < 2.0 && Math.hypot(dx, dy) < 2.0 &&
            (!@professions || @professions[index] && (item.kind != 2 || Professions.allowed?(@professions[index], item.weapon_id)))
        end
        next if seat.nil?
        item.active, item.ready_at = false, @time + RESPAWN_TIME
        id = if item.kind == 3
          weapons = Professions.weapons(@professions[seat]) - Professions::COMMON.select { |weapon| [4, 9].include?(weapon) }
          weapons.fetch(item.weapon_id % weapons.length)
        else
          item.weapon_id
        end
        [index, seat, item.kind, id]
      end
    end

    def drop(x, y, weapon_id)
      return if @slots.empty? || !weapon_id.is_a?(Integer) || !weapon_id.between?(0, @professions ? 16 : 12)
      return unless [x, y].all? { |value| value.is_a?(Numeric) && value.real? && value.finite? }
      x, y = x.round, y.round
      return unless @map.contains?(x, y) && @map.surface_at(x, y)
      index = @random.rand(@slots.length)
      @slots[index] = Item.new(x, y, 2, weapon_id, true, 0.0)
      index
    end

    def state
      return profession_state if @professions
      @slots.map do |item|
        value = item.active ? (item.x * @map.height + item.y) * 14 + (item.kind == 1 ? 0 : item.weapon_id + 1) + 1 : 0
        value.to_s(36).rjust(CODE_WIDTH, '0')
      end.join
    end

    def self.decode(state, map)
      return decode_professions(state, map) if state.is_a?(String) && state.start_with?('v')
      size = count(map)
      unless state.is_a?(String) && state.bytesize == size * CODE_WIDTH && state.match?(/\A[0-9a-z]*\z/)
        raise ArgumentError, 'invalid loot state'
      end
      state.scan(/.{5}/).map do |token|
        number = token.to_i(36)
        next if number.zero?
        cell, prize = (number - 1).divmod(14)
        x, y = cell.divmod(map.height)
        raise ArgumentError, 'loot position outside map floor' unless map.contains?(x, y) && map.surface_at(x, y)
        [x, y, prize.zero? ? 1 : 2, prize.zero? ? 1 : prize - 1]
      end
    end

    private

    def profession_state
      'v' + @slots.map do |item|
        prize = item.kind == 1 ? 0 : item.kind == 2 ? item.weapon_id + 1 : item.weapon_id + 18
        value = item.active ? (item.x * @map.height + item.y) * 54 + prize + 1 : 0
        value.to_s(36).rjust(CODE_WIDTH, '0')
      end.join
    end

    def self.decode_professions(state, map)
      data = state[1..]
      raise ArgumentError, 'invalid profession loot' unless data.length == count(map) * CODE_WIDTH && data.match?(/\A[0-9a-z]*\z/)
      data.scan(/.{5}/).map do |token|
        number = token.to_i(36)
        next if number.zero?
        cell, prize = (number - 1).divmod(54)
        x, y = cell.divmod(map.height)
        raise ArgumentError, 'loot position outside map floor' unless map.contains?(x, y) && map.surface_at(x, y)
        kind = prize.zero? ? 1 : prize <= 17 ? 2 : 3
        [x, y, kind, kind == 1 ? 1 : kind == 2 ? prize - 1 : prize - 18]
      end
    end

    def cells
      @cells ||= LootCells.new(@map.respond_to?(:loot_regions) ? @map.loot_regions : @map.surface_regions)
    end
  end
end
