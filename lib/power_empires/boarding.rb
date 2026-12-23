# frozen_string_literal: true

module GameRoomPowerEmpires
  # Reservations belong to the simulation. Until a passenger reaches the
  # carrier, it remains a normal, vulnerable unit in the land sector.
  module Boarding
    private
    def reserved_room(ship,except:nil)
      reservations=@boarding&.fetch(ship.id,nil) || {}
      room_in(ship)-reservations.sum { |id,volume| id==except ? 0 : volume }
    end

    def release_boarding(unit)
      ship_id=@boarding_ship&.delete(unit.id)
      return unless ship_id
      waiting=@boarding[ship_id]
      waiting&.delete(unit.id)
      if waiting&.empty?
        @boarding.delete(ship_id)
        ship=@entities[ship_id]
        ship.order=nil if ship && ship.order&.first==:board_wait
      end
    end

    def cancel_boarding(ship)
      waiting=@boarding&.delete(ship.id)
      return unless waiting
      waiting.each_key do |id|
        @boarding_ship.delete(id)
        rider=@entities[id]
        rider.order=nil if rider && rider.order==[:embark,ship.id]
      end
      # Pickup orders are implementation details, not the player's waypoints.
      @order_queues[ship.id]&.reject! { |row| row.first==:pickup }
      @order_queues.delete(ship.id) if @order_queues[ship.id]&.empty?
    end

    def reserve_boarding(ship,rider)
      return false unless accessible_deck?(ship)
      return false if vehicle_busy?(ship) || !@legacy_order_rules && @upgrades.key?(rider.id)
      return true if @boarding_ship&.[](rider.id)==ship.id
      return false unless MagicRules.accepts?(ship.kind,rider.kind)
      volume=MagicRules.passenger_volume(ship.kind,rider.kind)
      return false if volume>reserved_room(ship)
      set_order(rider,[:embark,ship.id])
      @boarding||={}; @boarding_ship||={}
      (@boarding[ship.id]||={})[rider.id]=volume
      @boarding_ship[rider.id]=ship.id
      true
    end

    def boarding_full(ship,partial:false)
      if @boarding_warning_batch
        @boarding_warning_batch[ship.id]=ship
        return
      end
      @boarding_warnings||={}
      key=[ship.seat,ship.id]
      return if @tick-@boarding_warnings.fetch(key,-32)<8
      @boarding_warnings[key]=@tick
      @boarding_warnings.delete_if { |_,at| @tick-at>32 }
      notice(ship.seat,World::BUILDINGS.key?(ship.kind) ? :posts_full : :transport_full,
        ship.sector,partial ? [ship.kind,ship.unit_number,true] : [ship.kind,ship.unit_number])
    end

    def collect_boarding_warnings
      previous=@boarding_warning_batch
      @boarding_warning_batch={}
      result=yield
      ships=@boarding_warning_batch.values
      @boarding_warning_batch=previous
      ships.each { |ship| boarding_full(ship,partial:result==:ok) }
      result
    ensure
      @boarding_warning_batch=previous
    end

    def embark_order(seat,list,target)
      ship=@owned[seat][target]
      return :transport unless ship && capacity_of(ship) && !ship.unfinished && !ship.aboard
      return :surface_first unless accessible_deck?(ship)
      return :vehicle_busy if vehicle_busy?(ship)
      return :passengers unless list.all? { |u| World::TROOPS[u.kind]&.last==:land }
      return :shore unless list.all? { |u| mobile_transport?(ship) ? loading_ground?(ship,u.sector) : boarding_place(u,ship) }
      accepted=0
      list.sort_by { |u| [boarding_distance(ship,u),u.unit_number,u.id] }.each do |rider|
        if reserve_boarding(ship,rider)
          accepted+=1
        end
      end
      boarding_full(ship,partial:accepted.positive?) if accepted<list.size
      start_boarding_wait(ship) if accepted.positive?
      accepted.positive? ? :ok : :passengers
    end

    def start_boarding_wait(ship)
      return unless mobile_transport?(ship) && @boarding&.key?(ship.id)
      # An explicit boarding order requests collection; one bounded set of
      # reservations replaces one pickup-queue item per soldier.
      ship.engaged_until=@tick
      forget_shuttle(ship)
      detach_search(ship) unless @legacy_order_rules
      ship.order=[:board_wait]
      @order_queues[ship.id]&.reject! { |row| row.first==:pickup }
      @order_queues.delete(ship.id) if @order_queues[ship.id]&.empty?
    end

    def drive_boarding(ship)
      waiting=@boarding&.fetch(ship.id,nil)
      return ship.order=nil unless waiting && !waiting.empty?
      rider=waiting.keys.filter_map { |id| @entities[id] }.
        min_by { |u| [boarding_distance(ship,u),u.unit_number,u.id] }
      return cancel_boarding(ship) unless rider
      if World::TROOPS[ship.kind]&.last==:air
        return move(ship,rider.sector) if ship.sector!=rider.sector
      elsif World::TROOPS[ship.kind]&.last==:water
        return unless loading_ground?(ship,rider.sector)
        dx,dy=unit_crossing(ship.sector,rider.sector)
        walk_to(ship,Terrain.point(dx*48,dy*48))
      end
    end

    def approach_boarding(unit,target)
      ship=@owned[unit.seat][target]
      unless ship && @boarding_ship&.[](unit.id)==ship.id && MagicRules.accepts?(ship.kind,unit.kind) && MagicRules.passenger_volume(ship.kind,unit.kind)<=room_in(ship)
        return set_order(unit,nil)
      end
      if World::TROOPS[ship.kind]&.last==:water
        return set_order(unit,nil) unless loading_ground?(ship,unit.sector)
        dx,dy=unit_crossing(unit.sector,ship.sector)
        return unless walk_to(unit,Terrain.point(dx*48,dy*48),metres(0.7))
        return unless at_boarding_shore?(ship,unit.sector)
      else
        beach=boarding_place(unit,ship)
        return if !beach && World::TROOPS[ship.kind]&.last==:air
        return set_order(unit,nil) unless beach
        return move(unit,beach) unless beach==unit.sector
        return unless walk_to(unit,ship.plot,metres(1))
      end
      board_rider(ship,unit)
    end

    def collect_passengers(ship,s,rider)
      candidates=rider ? [rider] : @sites[s].each_value.select { |u|
        u.seat==ship.seat && World::TROOPS[u.kind]&.last==:land && !u.aboard &&
          (!@boarding_ship&.key?(u.id) || @boarding_ship[u.id]==ship.id)
      }.sort_by { |u| [boarding_distance(ship,u),u.unit_number,u.id] }
      candidates.each { |u| reserve_boarding(ship,u) }
      start_boarding_wait(ship)
    end
  end
end
