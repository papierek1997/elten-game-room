# frozen_string_literal: true

module GameRoomPowerEmpires
  # An order given to a carrier moves the carrier, not the passenger.
  # Ships take people aboard only from a neighbouring, low shore. Aircraft
  # can fly to the designated square; a stationary garrison cannot.
  module TransportOrders
    LANDING_TICKS=4
    LANDING_PLACES=4

    def legacy_landings!
      raise ArgumentError,'battle already running' unless @tick.zero?
      @legacy_landings=true
    end

    private
    def loading_ground?(ship,s)
      return false unless map.sector?(s) && map.occupiable?(s,:land)
      return shore_between?(ship.sector,s) if ship.kind==:submarine
      case World::TROOPS[ship.kind]&.last
      when :water then map.adjacent(ship.sector).include?(s) && map.height_at(s).zero?
      when :air then map.next_step(ship.sector,s,:air,@teams[ship.seat])
      else ship.sector==s
      end
    end

    def carry_order(ship,action,target)
      return :transport unless capacity_of(ship)
      return :surface_first unless accessible_deck?(ship)
      return :vehicle_busy if action!=:unload && vehicle_busy?(ship)
      rider=@owned[ship.seat][target] if action==:load
      if action==:load
        return :upgrading if !@legacy_order_rules && rider && @upgrades.key?(rider.id)
        return :passengers unless rider && !rider.aboard && World::TROOPS[rider.kind]&.last==:land && MagicRules.accepts?(ship.kind,rider.kind) && MagicRules.passenger_volume(ship.kind,rider.kind)<=room_in(ship)
      elsif action==:unload
        return :transport unless @passengers[ship.id]&.any?
      end
      s=rider ? rider.sector : target
      reachable=loading_ground?(ship,s)
      if action==:unload && mobile_transport?(ship) && !@legacy_landings
        # A local aircraft lands at its current position. A boat must still
        # reach the water side of the crossing, even in an adjacent sector.
        here=reachable && at_landing?(ship,s)
        return :shore unless here || unloading_destination(ship,s)
        return :ok if ship.order==[:unload,s]
        set_order(ship,[:unload,s])
        ship.work=@tick+LANDING_TICKS if here
        return :ok
      end
      if action==:unload && mobile_transport?(ship) && (!reachable || ship.kind==:submarine && !at_boarding_shore?(ship,s))
        return :shore unless unloading_destination(ship,s)
        set_order(ship,[action,target])
        return :ok
      end
      return :shore unless reachable
      if World::TROOPS[ship.kind]&.last==:air && ship.sector!=s
        set_order(ship,[action,target])
      else
        # A refused destination must leave the existing passengers on their
        # way to the carrier. set_order already releases them for valid moves.
        cancel_boarding(ship)
        # Unloading on the spot sets no order of its own.
        end_shuttle(ship) if ship.order&.first==:shuttle
        finish_transport(ship,action,s,rider)
        return :no_passengers if !@legacy_order_rules && action==:load_all && !@boarding&.key?(ship.id)
      end
      :ok
    end

    def drive_transport(ship,action,target)
      rider=@owned[ship.seat][target] if action==:load
      return set_order(ship,nil) if action==:load && (!rider || rider.aboard)
      s=rider ? rider.sector : target
      if action==:unload && mobile_transport?(ship)
        local=!@legacy_landings && ship.work.positive? && at_landing?(ship,s)
        unless local
          ship.work=0 unless @legacy_landings
          return unless approach_unloading(ship,s)
        end
        set_order(ship,nil) if finish_transport(ship,action,s,nil)
        return
      end
      return set_order(ship,nil) unless loading_ground?(ship,s)
      return move(ship,s) if ship.sector!=s && World::TROOPS[ship.kind]&.last==:air
      set_order(ship,nil)
      finish_transport(ship,action,s,rider)
    end

    def board_rider(ship,u,initial:false)
      clear_order_queue(u.id)
      @imperative_orders.delete(u.id)
      set_order(u,nil)
      @sites[u.sector].delete(u.id)
      visibility(u.seat,u.sector,-1,u.kind)
      unit_detector(u,-1)
      u.aboard,u.embarked_at=ship.id,ship.sector
      (@passengers[ship.id]||={})[u.id]=MagicRules.passenger_volume(ship.kind,u.kind)
      refresh_rune(ship)
      refresh_barrier(ship) if ship.kind==:earthwork
      notice(u.seat,:embarked,ship.sector,ship.kind,ship.plot) unless initial
    end

    def land_passenger(ship,u,s,at)
      leave_rune(u,ship)
      u.aboard,u.sector,u.plot,u.ready=nil,s,at,@tick+1
      @sites[s][u.id]=u
      track_claim_entry(u,s) if @entry_claims && mobile_transport?(ship)
      @landings[ship.seat][[u.kind,s]]=true if @landings && u.embarked_at!=ship.sector
      u.embarked_at=nil
      visibility(u.seat,s,1,u.kind)
      unit_detector(u,1)
    end

    def at_landing?(ship,s)
      return ship.sector==s if ship.medium==:air
      loading_ground?(ship,s) && at_boarding_shore?(ship,s)
    end

    # Keep boarding order within each rank. Put infantry on the beach
    # first and leave active deck shooters in place for covering fire.
    def landing_order(ship,cargo)
      front=[]; others=[]; archers=[]; shooters=[]
      slots=@deck_slots[ship.id]
      cargo.each_key do |id|
        kind=@entities.fetch(id).kind
        if %i[infantry grunt zombie stone_golem].include?(kind)
          front<<id
        elsif slots&.any? { |slot| slot && slot[0]==id }
          shooters<<id
        elsif FleetRules::ARCHERS.include?(kind)
          archers<<id
        else
          others<<id
        end
      end
      front+others+archers+shooters
    end

    def finish_transport(ship,action,s,rider)
      return collect_passengers(ship,s,rider) unless action==:unload
      cargo=@passengers[ship.id]
      return true unless cargo
      timed=!@legacy_landings && mobile_transport?(ship)
      # Work belongs to this order. A replacement order cancels the timer,
      # never the remaining passengers. A full second precedes every wave.
      if timed
        ship.work=@tick+LANDING_TICKS if ship.work.zero?
        return false if @tick<ship.work
      end
      origin=ship.plot
      if ship.sector!=s
        dx,dy=unit_crossing(s,ship.sector)
        origin=Terrain.point(dx*48,dy*48)
      end
      spots=free_landings(s,:land,origin:origin,maximum:cargo.size)
      initial=cargo.size
      places=LANDING_PLACES
      ids=timed ? landing_order(ship,cargo) : cargo.keys
      ids.each do |uid|
        break if spots.empty? || timed && places.zero?
        volume=cargo.fetch(uid)
        next if timed && volume>places
        land_passenger(ship,@entities.fetch(uid),s,spots.shift)
        cargo.delete(uid)
        places-=volume
      end
      @passengers.delete(ship.id) if cargo.empty?
      refresh_deck(ship) if timed
      refresh_rune(ship)
      refresh_barrier(ship) if ship.kind==:earthwork
      notice(ship.seat,:disembarked,s,ship.kind) if cargo.size<initial
      if timed && !cargo.empty? && !spots.empty?
        ship.work=@tick+LANDING_TICKS
        return false
      end
      ship.work=0 if timed
      notice(ship.seat,:unload_blocked,s,ship.kind) if !cargo.empty? && mobile_transport?(ship)
      true
    end
  end
end
