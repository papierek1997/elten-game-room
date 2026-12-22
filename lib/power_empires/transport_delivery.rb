# frozen_string_literal: true

module GameRoomPowerEmpires
  # A delivery owns its outward and return legs. Ordinary combat does not
  # replace either leg; a new player order still cancels the whole journey.
  module TransportDelivery
    private
    def issue_transport_order(ship,action,target)
      case action
      when :unload_here then target.nil? ? unload_here(ship) : :invalid
      when :deliver then delivery_order(ship,target)
      when :shuttle then shuttle_order(ship,target)
      else carry_order(ship,action,target)
      end
    end

    def transport_work(ship,action,target,origin)
      case action
      when :deliver then drive_delivery(ship,target,origin)
      when :return_delivery then drive_delivery_return(ship,target,origin)
      else drive_transport(ship,action,target)
      end
    end
    def mobile_transport?(ship)
      World::TRANSPORT.key?(ship.kind) && World::TROOPS.key?(ship.kind)
    end

    def unload_here(ship)
      return :transport unless mobile_transport?(ship)
      return :transport unless @passengers[ship.id]&.any?
      target=ship.sector
      if World::TROOPS.fetch(ship.kind).last==:water
        target=map.adjacent(ship.sector).select { |s| shore_between?(ship.sector,s) }.
          min_by { |s| [boarding_shore_distance(ship,s),s] }
      end
      return :shore unless target && loading_ground?(ship,target)
      set_order(ship,nil)
      finish_transport(ship,:unload,target,nil)
      :ok
    end

    def delivery_order(ship,target)
      return :transport unless mobile_transport?(ship) && @passengers[ship.id]&.any?
      return :shore unless unloading_destination(ship,target)
      set_order(ship,[:deliver,target,[ship.sector,ship.plot]])
      :ok
    end

    def unloading_destination(ship,target)
      return unless map.sector?(target) && map.occupiable?(target,:land)
      medium=World::TROOPS.fetch(ship.kind).last
      if medium==:water
        candidates=map.adjacent(target).select { |s| shore_between?(s,target) }
        shore=candidates.filter_map do |s|
          distance=map.routes_to(s,:water,@teams[ship.seat])&.last&.[](ship.sector)
          [distance,s] if distance
        end.min
        return unless shore
        s=shore.last
        dx,dy=unit_crossing(s,target)
        [s,Terrain.point(dx*48,dy*48)]
      elsif map.next_step(ship.sector,target,medium,@teams[ship.seat])
        [target,Terrain::CENTER]
      end
    end

    def boarding_shore_distance(ship,s)
      dx,dy=unit_crossing(ship.sector,s)
      x,y=ship.plot.divmod(101)
      (x-(50+dx*48))**2+(y-(50+dy*48))**2
    end

    def drive_delivery_return(ship,sector,point)
      if ship.sector!=sector
        return if move(ship,sector)
        notice(ship.seat,:queue_failed,ship.sector,ship.kind)
        return set_order(ship,nil)
      end
      set_order(ship,nil) if walk_to(ship,point)
    end

    def drive_delivery(ship,target,origin)
      return unless approach_unloading(ship,target)
      finish_transport(ship,:unload,target,nil)
      # One attempt at the destination: any passengers that could not land
      # stay aboard and return with the vehicle. Never load a fresh group.
      set_order(ship,[:return_delivery,*origin])
    end

    def approach_unloading(ship,target)
      destination=unloading_destination(ship,target)
      unless destination
        notice(ship.seat,:queue_failed,ship.sector,ship.kind)
        set_order(ship,nil)
        return false
      end
      sector,point=destination
      if ship.sector!=sector
        move(ship,sector)
        return false
      end
      walk_to(ship,point)
    end
  end
end
