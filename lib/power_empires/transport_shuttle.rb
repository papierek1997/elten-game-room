# frozen_string_literal: true

module GameRoomPowerEmpires
  # A resource shuttle carries its crew of workers, and any soldiers guarding
  # them, between a deposit and the nearest store, without a town hall at
  # the deposit. Out: fly to the deposit and land the crew. Dig: wait,
  # exposed, while each worker mines one load and boards with it; guards
  # board last. Home: fly to the store and land the crew. Drop: workers
  # carry their loads into the store as usual and board again. A shuttled
  # load earns no storage bonus. A new order to the vehicle ends the cycle;
  # a new order to a crew member, including stop, takes it out of the crew.
  module TransportShuttle
    # Ticks the vehicle waits for guards once every worker is aboard.
    GUARD_WAIT=40

    private
    def shuttle_order(ship,target)
      return :transport unless mobile_transport?(ship)
      sector,material=target if target.is_a?(Array) && target.size==2
      return :deposit unless map.sector?(sector) && material.is_a?(Integer) && material.between?(0,@materials-1) &&
        (@legacy_order_rules ? @stock[sector]&.[](material).to_i.positive? : known_deposit?(ship.seat,sector,material))
      crew=(@passengers[ship.id] || {}).keys.filter_map { |id| @entities[id] }
      return @legacy_order_rules ? :passengers : :no_crew unless crew.any? { |u| World::WORKERS.include?(u.kind) }
      destination=unloading_destination(ship,sector)
      return :shore unless destination
      return :store unless shuttle_home(ship,material)
      start_delivery(ship,[:shuttle,sector,material,:out],destination)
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
    # Player orders release members in release_retasked_crew.
    def shuttle_crew(ship)
      ids=@shuttle_crew&.fetch(ship.id,nil) || {}
      ids.keys.filter_map do |id|
        u=@entities[id]
        member=u && u.seat==ship.seat && (u.aboard==ship.id || u.order.nil? || u.order==[:embark,ship.id] ||
          u.order&.first==:gather && u.order[1]==ship.order[1])
        leave_shuttle(id) unless member
        u if member
      end
    end

    def leave_shuttle(id)
      ship_id=@shuttle_of&.delete(id)
      @shuttle_crew[ship_id]&.delete(id) if ship_id
    end

    # Yields to an accepted player order. A unit that was stopped or given
    # different work no longer belongs to a shuttle's crew.
    def release_retasked_crew(action,units)
      return yield unless @shuttle_of && !@shuttle_of.empty?
      before=units.compact.select { |u| @shuttle_of.key?(u.id) }.to_h { |u| [u,u.order] }
      result=yield
      before.each { |u,order| leave_shuttle(u.id) if action==:stop || u.order!=order } if result==:ok
      result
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
      return unless finish_transport(ship,:unload,sector,nil)
      crew.each { |u| set_order(u,World::WORKERS.include?(u.kind) ? [:gather,sector,material] : nil) unless u.aboard }
      ship.order=[:shuttle,sector,material,:dig,nil]
    end

    def shuttle_dig(ship,crew,sector,material)
      left=@stock[sector]&.[](material).to_i.positive?
      workers,guards=crew.partition { |u| World::WORKERS.include?(u.kind) }
      # A worker boards with its load, or empty-handed once the deposit is gone.
      # Those still walking or mining get here through shuttle_worker.
      workers.each do |u|
        next if u.aboard
        return_to_shuttle(ship,u) if u.order.nil? || (u.cargo || !left) && shuttle_boarding_ground?(ship,u.sector)
      end
      return unless workers.all? { |u| u.aboard==ship.id }
      ship.order[4] ||= @tick
      guards.each { |u| return_to_shuttle(ship,u) unless u.aboard }
      return unless guards.all? { |u| u.aboard==ship.id } || @tick-ship.order[4]>=GUARD_WAIT
      guards.reject { |u| u.aboard==ship.id }.each { |u| leave_shuttle(u.id) }
      cancel_boarding(ship)
      ship.order=[:shuttle,sector,material,:home]
    end

    def shuttle_homeward(ship,crew,sector,material)
      home=shuttle_home(ship,crew.find(&:cargo)&.cargo&.first || material)
      return abandon_shuttle(ship,crew,sector,material) unless home
      return unless approach_unloading(ship,home)
      return unless finish_transport(ship,:unload,home,nil)
      ship.order=[:shuttle,sector,material,:drop,home]
      crew.each do |u|
        next if u.aboard
        if World::WORKERS.include?(u.kind) && u.cargo
          set_order(u,[:gather,sector,material])
        else
          return_to_shuttle(ship,u)
        end
      end
    end

    def shuttle_drop(ship,crew,sector,material)
      # A longer walk can end at another landing, see shuttle_landing.
      return unless approach_unloading(ship,ship.order[4])
      # The deposit ran out. Do not send the first wave back aboard while
      # waiting for the rest of the crew to leave the carrier.
      if ship.work.positive?
        end_shuttle(ship) if finish_transport(ship,:unload,ship.order[4],nil)
        return
      end
      ashore=crew.reject { |u| u.aboard==ship.id }
      ashore.each do |u|
        next unless u.cargo ? !store_for(u,u.cargo.first) : u.order&.first!=:gather
        # The store is gone. Take the load to another one, if there is any.
        if u.cargo && [nil,ship.order[4]].include?(shuttle_home(ship,u.cargo.first))
          return abandon_shuttle(ship,crew,sector,u.cargo.first)
        end
        return_to_shuttle(ship,u)
      end
      return unless ashore.empty?
      if crew.any? { |u| World::WORKERS.include?(u.kind) && u.cargo }
        ship.order=[:shuttle,sector,material,:home]
      elsif @stock[sector]&.[](material).to_i.positive?
        ship.order=[:shuttle,sector,material,:out]
      else
        end_shuttle(ship) if finish_transport(ship,:unload,ship.order[4],nil)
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
      when :drop
        return false if unit.cargo
      else return false
      end
      return_to_shuttle(ship,unit)
      true
    end

    # Boarding needs the vehicle's own square, or its shore for a boat. Walk
    # there first when the store or the work lies further inland. The only
    # place where a crew boards with a load, so every such load is marked.
    def return_to_shuttle(ship,unit)
      unit.cargo=[*unit.cargo.first(2),:shuttle] if unit.cargo
      return reserve_boarding(ship,unit) if shuttle_boarding_ground?(ship,unit.sector)
      place=World::TROOPS.fetch(ship.kind).last==:water ? shuttle_landing(ship,unit) : ship.sector
      # Keep the gathering order: it calls shuttle_worker on every step.
      if World::WORKERS.include?(unit.kind) && unit.order&.first!=:gather
        set_order(unit,[:gather,ship.order[1],ship.order[2]])
      end
      return if place && move(unit,place)
      leave_shuttle(unit.id)
      set_order(unit,nil)
      notice(unit.seat,:queue_failed,unit.sector,unit.kind)
    end

    def shuttle_boarding_ground?(ship,s)
      World::TROOPS.fetch(ship.kind).last==:water ? loading_ground?(ship,s) : ship.sector==s
    end

    # The shore where the crew landed, or a new one when the way back has
    # closed. The boat follows unless a colleague can still use the old one.
    def shuttle_landing(ship,unit)
      drop=ship.order[3]==:drop
      current=drop ? ship.order[4] : ship.order[1]
      team=@teams[ship.seat]
      return current if map.next_step(unit.sector,current,:land,team)
      return unless drop
      others=shuttle_crew(ship).reject { |u| u.aboard || u==unit }
      return if others.any? { |u| map.next_step(u.sector,current,:land,team) }
      place=shuttle_shore(ship,unit.sector)
      ship.order=[*ship.order.first(4),place] if place
      place
    end

    # Tell the player once why the cycle stopped. Loads stay with the crew.
    def abandon_shuttle(ship,crew,sector,material)
      worker=crew.find { |u| World::WORKERS.include?(u.kind) }
      report_missing_store(worker,sector,material)
      end_shuttle(ship)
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
          landing=shuttle_shore(ship,v.sector)
          [map.distance(landing,v.sector),map.distance(ship.sector,landing),v.id,landing] if landing
        end.min&.last
      else
        stores.select { |v| unloading_destination(ship,v.sector) }.min_by { |v| [map.distance(ship.sector,v.sector),v.id] }&.sector
      end
    end

    # The low shore nearest to a square of the same land.
    def shuttle_shore(ship,inland)
      flow=map.flow(inland,:land,@teams[ship.seat])
      land=flow ? flow.each_index.select { |s| flow[s] } : [inland]
      land.select { |s| unloading_destination(ship,s) }.min_by { |s| [s==inland ? 0 : map.distance(s,inland),s] }
    end
  end
end
