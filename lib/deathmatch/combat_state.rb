require_relative 'professions'

module GameRoomDeathmatch
  module CombatState
    WIDTHS = [1, 2, 1, 2, 2, 1, 3, 2].freeze
    LIMITS = [4, 800, 20, 300, 100, 8, 6000, 500].freeze
    WIDTH = WIDTHS.sum
    module_function

    def encode(rows)
      rows.map do |row|
        row.each_with_index.map { |value, index| value.to_s(36).rjust(WIDTHS[index], '0') }.join
      end.join
    end

    def decode(value, count)
      raise ArgumentError, 'invalid combat state' unless value.is_a?(String) && value.length == count * WIDTH && value.match?(/\A[0-9a-z]*\z/)
      value.scan(/.{#{WIDTH}}/).map do |token|
        offset = 0
        WIDTHS.each_with_index.map do |width, index|
          number = token[offset, width].to_i(36)
          offset += width
          raise ArgumentError, 'invalid combat value' if number > LIMITS[index]
          number
        end
      end
    end
  end
end
