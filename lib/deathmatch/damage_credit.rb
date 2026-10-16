module GameRoomDeathmatch
  # Life-scoped, bounded damage evidence. It is independent of the optional
  # match log and counts actual lost HP, including poison, not attempted shots.
  class DamageCredit
    WINDOW = 20.0
    LIMIT = 2048

    def initialize
      @damage = Array.new(8) { [] }
    end

    def record(source, victim, amount, at)
      return unless source.is_a?(Integer) && source.between?(0, 7) && source != victim && amount > 0
      rows = @damage.fetch(victim)
      rows.reject! { |row| at - row[0] > WINDOW }
      rows << [at, source, amount]
      rows.shift while rows.length > LIMIT
    end

    def assistants(victim, killer, at, max_health, eligible: ->(_) { true })
      totals = Hash.new(0)
      @damage.fetch(victim).each do |time, source, amount|
        totals[source] += amount if at - time <= WINDOW && source != killer && eligible.call(source)
      end
      totals.select { |_, amount| amount * 10 >= max_health * 3 }.keys.sort
    end

    def new_life(seat)
      @damage.fetch(seat).clear
    end

    def replace_seat(seat)
      new_life(seat)
      @damage.each { |rows| rows.reject! { |_, source, _| source == seat } }
    end
  end
end
