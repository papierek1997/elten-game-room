# frozen_string_literal: true

module GameRoomPowerEmpires
  # Only the authority decides. No path search, view, speech or wall clock
  # participates in the result. In an ordinary economy this is two key lookups.
  module Survival
    def legacy_survival_rules!
      raise ArgumentError, 'survival rules already in use' unless @tick.zero?
      @legacy_survival=true
    end

    def survival_rules?
      !@legacy_survival && @public_seats>1 && @scripts && @scripts.elimination_only?
    end

    def settlement_lost?(seat)
      return false unless @surviving[seat].zero?
      return true unless survival_rules?
      return false if @mounted.each_key.any? { |id| @owned[seat].key?(id) }
      @number_pools[seat].none? { |kind,_| World::BUILDINGS.key?(kind) && @weapons[kind] }
    end

    def economic_defeats
      @survival ? @survival.each_index.select { |i| @survival[i]==:no_recovery } : []
    end

    private

    def check_survival
      return unless survival_rules?
      @survival ||= Array.new(@public_seats)
      gone=[]
      @public_seats.times do |seat|
        next if @withdrawn[seat] || @scripts.eliminated?(seat)
        state=survival_state(seat)
        next if @survival[seat]==state
        @survival[seat]=state
        if state==:no_recovery
          gone << seat
        elsif state && !settlement_lost?(seat)
          notice(seat,state,0,nil)
        end
      end
      # Score all seats against the same snapshot, including simultaneous losses.
      gone.each { |seat| @scripts.retire(seat) }
      gone.each { |seat| remove_side(seat) }
      @outcome=:draw if !gone.empty? && @public_seats.times.all? { |i| @scripts.eliminated?(i) }
    end

    # nil means a builder exists or can be funded. Do not penalise a player
    # because the builder is in a transport, the base is upgrading or all
    # available housing is temporarily occupied by a surviving army.
    def survival_state(seat)
      numbers=@number_pools[seat]
      return if World::WORKERS.any? { |k| numbers.key?(k) }
      ledger=@economies.fetch(seat)
      budget=ledger.recoverable_resources
      troops=defence=false
      producers=[]
      @owned[seat].each_value do |u|
        kind=u.kind
        if u.unfinished
          # Cancelling somebody else's foundation returns nothing.
          next if !@legacy_order_rules && @unpaid_sites&.key?(u.id)
          g,w=World::BUILDINGS.fetch(kind)
          budget[0]+=g
          budget[1]+=w
          next
        end
        if (upgrade=@upgrades[u.id] || @paused_upgrades[u.id])
          g,w=TechTree.upgrade_cost(kind,upgrade.first)
          budget[0]+=g
          budget[1]+=w
          defence=true if @weapons[upgrade.first]
        end
        if (job=@refits[u.id]) && job[:paid]
          budget[0]+=job[:cost][0]*job[:remaining]/job[:total]
          budget[1]+=job[:cost][1]*job[:remaining]/job[:total]
        end
        if World::TROOPS.key?(kind)
          troops=true if field_force?(kind)
        else
          defence=true if @weapons[kind] || @mounted.key?(u.id)
          next unless Training::BUILDINGS.key?(kind)
          producers << kind
          # A funded recruit may already have reserved the last place.
          training=ledger.status(u.id)&.[](:training)
          return if World::WORKERS.include?(training)
          troops=true if training && field_force?(training)
        end
      end
      producers.uniq.each do |producer|
        @tree.list(producer,'can_train').each do |kind|
          next unless can_plan_train?(seat,kind)
          g,w,food,_,stone=Training::UNITS.fetch(kind)
          next if budget[0]<g || budget[1]<w || budget[2]<stone.to_i
          next if food.positive? && ledger.capacity-ledger.occupied<food
          return if World::WORKERS.include?(kind)
          troops=true if field_force?(kind)
        end
      end
      return :army_only if troops
      defence ? :defences_only : :no_recovery
    end

    def field_force?(kind)
      @weapons.key?(kind) || %i[priest mage necromancer].include?(kind)
    end
  end
end
