# frozen_string_literal: true

module GameRoomPowerEmpires
  # A resource shuttle carries its crew of workers, and any soldiers guarding
  # them, between a deposit and the nearest store, without a town hall at
  # the deposit. Out: fly to the deposit and land the crew. Dig: wait,
  # exposed, while each worker mines one load and boards with it; guards
  # board last. Home: fly to the store and land the crew. Drop: workers
  # carry their loads into the store as usual and board again. A shuttled
  # load earns no storage bonus. A new order to the vehicle ends the cycle.
  module TransportShuttle
    # Ticks the vehicle waits for guards once every worker is aboard.
    GUARD_WAIT=40

    private
    def shuttle_order(ship,target)
      return :transport unless mobile_transport?(ship)
      sector,material=target if target.is_a?(Array) && target.size==2
      return :deposit unless map.sector?(sector) && material.is_a?(Integer) && material.between?(0,@materials-1) &&
        @stock[sector]&.[](material).to_i.positive?
      crew=(@passengers[ship.id] || {}).keys.filter_map { |id| @entities[id] }
      return :passengers unless crew.any? { |u| World::WORKERS.include?(u.kind) }
      return :shore unless unloading_destination(ship,sector)
      return :store unless shuttle_home(ship,material)
      set_order(ship,[:shuttle,sector,material,:out])
      (@shuttle_crew||={})[ship.id]=crew.to_h { |u| [u.id,true] }
      @shuttle_of||={}
      crew.each { |u| @shuttle_of[u.id]=ship.id }
      :ok
    end

    def drive_shuttle(ship,sector,material)
      crew=shuttle_crew(ship)
      return end_shuttle(ship) if crew.none? { |u| World::WORKERS.include?(u.kind) }
      case ship.order[3]
      when :out then shuttle_outward(ship,crew,sector,material)
      when :dig then shuttle_dig(ship,crew,sector,material)
      when :home then shuttle_homeward(ship,crew,sector,material)
      when :drop then shuttle_drop(ship,crew,sector,material)
      end
    end

    # A crew member stays in the cycle while it follows the cycle: aboard,
    # walking to the vehicle, gathering this deposit or carrying a load.
    # Any other order from the player takes it out of the crew.
    def shuttle_crew(ship)
      ids=@shuttle_crew&.fetch(ship.id,nil) || {}
      ids.keys.filter_map do |id|
        u=@entities[id]
        member=u && u.seat==ship.seat && (u.aboard==ship.id || u.order.nil? || u.order==[:embark,ship.id] ||
          u.order&.first==:gather && u.order[1]==ship.order[1])
        unless member
          ids.delete(id)
          @shuttle_of&.delete(id)
        end
        u if member
      end
    end

    def end_shuttle(ship)
      forget_shuttle(ship)
      set_order(ship,nil)
    end

    def forget_shuttle(ship)
      @shuttle_crew&.delete(ship.id)&.each_key { |id| @shuttle_of&.delete(id) }
    end

    def shuttle_outward(ship,crew,sector,material)
      return unless approach_unloading(ship,sector)
      finish_transport(ship,:unload,sector,nil)
      crew.each { |u| set_order(u,World::WORKERS.include?(u.kind) ? [:gather,sector,material] : nil) unless u.aboard }
      ship.order=[:shuttle,sector,material,:dig,nil]
    end

    def shuttle_dig(ship,crew,sector,material)
      left=@stock[sector][material].positive?
      workers,guards=crew.partition { |u| World::WORKERS.include?(u.kind) }
      # A worker boards with its load, or empty-handed once the deposit is gone.
      workers.each { |u| reserve_boarding(ship,u) if !u.aboard && (u.cargo || !left) }
      return unless workers.all? { |u| u.aboard==ship.id }
      ship.order[4] ||= @tick
      guards.each { |u| reserve_boarding(ship,u) unless u.aboard }
      return unless guards.all? { |u| u.aboard==ship.id } || @tick-ship.order[4]>=GUARD_WAIT
      guards.reject { |u| u.aboard==ship.id }.each { |u| @shuttle_crew[ship.id].delete(u.id); @shuttle_of.delete(u.id) }
      cancel_boarding(ship)
      ship.order=[:shuttle,sector,material,:home]
    end

    def shuttle_homeward(ship,crew,sector,material)
      home=shuttle_home(ship,material)
      return end_shuttle(ship) unless home
      return unless approach_unloading(ship,home)
      finish_transport(ship,:unload,home,nil)
      crew.each do |u|
        next if u.aboard
        if World::WORKERS.include?(u.kind) && u.cargo
          set_order(u,[:gather,sector,material])
        else
          reserve_boarding(ship,u)
        end
      end
      ship.order=[:shuttle,sector,material,:drop,home]
    end

    def shuttle_drop(ship,crew,sector,material)
      return unless crew.all? { |u| u.aboard==ship.id }
      if @stock[sector][material].positive?
        ship.order=[:shuttle,sector,material,:out]
      else
        finish_transport(ship,:unload,ship.order[4],nil)
        end_shuttle(ship)
      end
    end

    # Called by a gathering worker before its usual step. Returns true when
    # the shuttle takes over: boarding with a load at the deposit, or boarding
    # again after the load is in the store.
    def shuttle_worker(unit)
      ship=@shuttle_of && @entities[@shuttle_of[unit.id]]
      return false unless ship && ship.order&.first==:shuttle && !unit.aboard
      case ship.order[3]
      when :dig
        return false unless unit.cargo
        unit.cargo=[*unit.cargo.first(2),:shuttle]
        reserve_boarding(ship,unit)
      when :drop
        return false if unit.cargo
        reserve_boarding(ship,unit)
      else return false
      end
      true
    end

    # Where the vehicle lands its crew near the nearest store of the
    # material: the store's own square for aircraft, the closest low shore
    # of the store's land for boats.
    def shuttle_home(ship,material)
      team=@teams[ship.seat]
      stores=@friends[team].flat_map { |n| @depots[n].values }.
        select { |v| !v.unfinished && @tree.list(v.kind,'storable_resource_types').include?(material.to_s) }
      if World::TROOPS.fetch(ship.kind).last==:water
        stores.filter_map do |v|
          flow=map.flow(v.sector,:land,team)
          land=flow ? flow.each_index.select { |s| flow[s] } : [v.sector]
          walk=->(s) { s==v.sector ? 0 : map.distance(s,v.sector) }
          landing=land.select { |s| unloading_destination(ship,s) }.min_by { |s| [walk.(s),s] }
          [walk.(landing),map.distance(ship.sector,landing),v.id,landing] if landing
        end.min&.last
      else
        stores.select { |v| unloading_destination(ship,v.sector) }.min_by { |v| [map.distance(ship.sector,v.sector),v.id] }&.sector
      end
    end
  end
end
