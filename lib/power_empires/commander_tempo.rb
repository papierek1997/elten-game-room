# frozen_string_literal: true
module GameRoomPowerEmpires
  # Opening restraint changes the commander's decisions, never unit stats,
  # prices or map-authored starting armies. All deadlines use game ticks.
  module CommanderTempo
    ADVANCED_AFTER={easy:1920,normal:1440,hard:960}.freeze
    ADVANCED_FORCE=%i[catapult mage necromancer dragon gunship destroyer battleship submarine].freeze
    private
    def advanced_opening?(tick)
      @strategy>=7 && tick<ADVANCED_AFTER.fetch(@level)
    end

    def opening_expedition(turn,army)
      return army unless advanced_opening?(turn.tick)
      reserve,ordinary=army.partition { |u| ADVANCED_FORCE.include?(u[1]) }
      # Defenders have already been assigned. Remaining heavy troops stay
      # at home, able to defend, without joining a raid or transport batch.
      reserve.group_by { |u| u[2]==turn.home }.each do |home,group|
        order=home ? [:hold] : [:scout,turn.home]
        group.reject { |u| u[5]==order }.each_slice(64) do |batch|
          @seat.order(order.first,batch.map(&:first),order[1])
        end
      end
      ordinary
    end
  end
end
