# frozen_string_literal: true
module GameRoomPowerEmpires
  # Orders introduced with journal 28 and mission format 15 end aloud when
  # their route closes and never leave hidden state behind. Older journals
  # replay with the rules under which their orders were recorded.
  module OrderRules
    def legacy_order_rules!
      raise ArgumentError,'battle already running' unless @tick.zero?
      @legacy_order_rules=true
      @economies.each(&:legacy_resumption!)
    end

    private

    # Move on a standing job. A closed route releases the unit and its queue.
    def travel(unit,to)
      return true if move(unit,to)
      close_order(unit) unless @legacy_order_rules
      false
    end

    def close_order(unit)
      set_order(unit,nil)
      notice(unit.seat,:route_closed,unit.sector,unit.kind)
    end

    # Refitting or a deck spell would silently drop every reservation.
    def vehicle_busy?(ship)
      !@legacy_order_rules && (@refits.key?(ship.id) || @deck_casts.key?(ship.id))
    end

    # A caster keeps walking when nobody sees the target any more. Nothing
    # about the hidden sector may influence the walk or its result.
    def approach_unseen(caster,spell,target,detail,point,travelling)
      return :sector if @legacy_order_rules || !travelling || spell==:conversion
      approach_spell(caster,spell,target,detail,nil,point,true) || :sector
    end

    # What this team may know about a deposit, not what is really there.
    def known_deposit?(seat,sector,material)
      return visible_stock(seat,sector)[material].positive? if visible?(seat,sector)
      @charting[seat] || @charted_deposits[@teams[seat]].key?(sector)
    end
  end
end
