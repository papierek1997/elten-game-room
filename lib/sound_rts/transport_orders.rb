# frozen_string_literal: true

module GameRoomRTS
  # An order given to a carrier moves the carrier, not the passenger.
  # Ships take people aboard only from a neighbouring, low shore. Aircraft
  # can fly to the designated square; a stationary garrison cannot.
  module TransportOrders
    private
    def loading_ground?(ship,s)
      return false unless map.sector?(s) && map.occupiable?(s,:land)
      case World::TROOPS[ship.kind]&.last
      when :water then map.adjacent(ship.sector).include?(s) && map.height_at(s).zero?
      when :air then map.next_step(ship.sector,s,:air,@teams[ship.seat])
      else ship.sector==s
      end
    end

    def carry_order(ship,action,target)
      return :transport unless World::TRANSPORT.key?(ship.kind)
      rider=@owned[ship.seat][target] if action==:load
      if action==:load
        return :passengers unless rider && !rider.aboard && World::TROOPS[rider.kind]&.last==:land && World::VOLUME.fetch(rider.kind)<=room_in(ship)
      elsif action==:unload
        return :transport unless @passengers[ship.id]&.any?
      end
      s=rider ? rider.sector : target
      if action==:unload && mobile_transport?(ship) && !loading_ground?(ship,s)
        return :shore unless unloading_destination(ship,s)
        set_order(ship,[action,target])
        return :ok
      end
      return :shore unless loading_ground?(ship,s)
      if World::TROOPS[ship.kind]&.last==:air && ship.sector!=s
        set_order(ship,[action,target])
      else
        finish_transport(ship,action,s,rider)
      end
      :ok
    end

    def drive_transport(ship,action,target)
      rider=@owned[ship.seat][target] if action==:load
      return set_order(ship,nil) if action==:load && (!rider || rider.aboard)
      s=rider ? rider.sector : target
      if action==:unload && mobile_transport?(ship)
        return unless approach_unloading(ship,s)
        set_order(ship,nil)
        return finish_transport(ship,action,s,nil)
      end
      return set_order(ship,nil) unless loading_ground?(ship,s)
      return move(ship,s) if ship.sector!=s && World::TROOPS[ship.kind]&.last==:air
      set_order(ship,nil)
      finish_transport(ship,action,s,rider)
    end

    def board_rider(ship,u)
      @order_queues.delete(u.id)
      @imperative_orders.delete(u.id)
      set_order(u,nil)
      @sites[u.sector].delete(u.id)
      visibility(u.seat,u.sector,-1,u.kind)
      detector(u.seat,u.sector,-1) if detector?(u)
      u.aboard,u.embarked_at=ship.id,ship.sector
      (@passengers[ship.id]||={})[u.id]=World::VOLUME.fetch(u.kind)
      refresh_barrier(ship) if ship.kind==:earthwork
      notice(u.seat,:embarked,ship.sector,ship.kind,ship.plot)
    end

    def finish_transport(ship,action,s,rider)
      if action==:unload
        origin=ship.plot
        if ship.sector!=s
          dx,dy=unit_crossing(s,ship.sector)
          origin=Terrain.point(dx*48,dy*48)
        end
        spots=free_landings(s,:land,origin:origin)
        cargo=@passengers[ship.id]
        return unless cargo
        initial=cargo.size
        cargo.delete_if do |uid,_|
          at=spots.shift
          next false unless at
          u=@entities.fetch(uid)
          u.aboard,u.sector,u.plot,u.ready=nil,s,at,@tick+1
          @sites[s][uid]=u
          @landings[ship.seat][[u.kind,s]]=true if @landings && u.embarked_at!=ship.sector
          u.embarked_at=nil
          visibility(u.seat,s,1,u.kind)
          detector(u.seat,s,1) if detector?(u)
          true
        end
        @passengers.delete(ship.id) if cargo.empty?
        refresh_barrier(ship) if ship.kind==:earthwork
        notice(ship.seat,:disembarked,s,ship.kind) if cargo.size<initial
        notice(ship.seat,:unload_blocked,s,ship.kind) if !cargo.empty? && mobile_transport?(ship)
      else
        candidates=rider ? [rider] : @sites[s].each_value.select { |u|
          u.seat==ship.seat && World::TROOPS[u.kind]&.last==:land && !u.aboard
        }.sort_by { |u| [boarding_distance(ship,u),u.unit_number,u.id] }
        candidates.each { |u| board_rider(ship,u) if World::VOLUME.fetch(u.kind)<=room_in(ship) }
      end
    end
  end
end
