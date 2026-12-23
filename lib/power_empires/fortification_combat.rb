# frozen_string_literal: true
module GameRoomPowerEmpires
  module FortificationCombat
    private

    # Earthworks have a narrow, open passage until a garrison controls it.
    # Update route caches only when construction, ownership or occupancy changes.
    def refresh_barrier(unit)
      return unless unit && @barriers
      access=case unit.kind
        when :earthwork
          @teams[unit.seat] if !unit.unfinished && @passengers[unit.id]&.any?
        when :gate,:massive_gate then @teams[unit.seat]
        when :wall,:massive_wall then :wall
        else return
        end
      @barriers.each { |(a,b),v| map.barrier(a,b,access) if v.equal?(unit) }
    end

    # A barrier occupies its passage even though its entity is stored in just
    # one sector. Attacking that barrier does not grant passage through it.
    def barrier_facing?(target,from)
      @barriers && @barriers[[from,target.sector].minmax].equal?(target)
    end

    # An order against a shore target need not find a sea route onto land.
    # Project the target onto the nearest point of the ship's own square.
    # Range and hit rolls are still evaluated at the real firing position.
    def coastal_sector?(ship,sector)
      ship.kind==:destroyer && !@legacy_coastal_rules && map.distance(ship.sector,sector)==1 &&
        map.occupiable?(sector,:land) && !map.occupiable?(sector,:water)
    end

    def coastal_point(ship,target)
      sx=ship.sector%map.width
      sy=ship.sector/map.width
      x,y=target.plot.divmod(101)
      x+=(target.sector%map.width-sx)*100
      y+=(target.sector/map.width-sy)*100
      px=x.clamp(0,100); py=y.clamp(0,100)
      return if (x-px)**2+(y-py)**2>(@weapons.fetch(ship.kind).max+@contact_margin)**2
      px*101+py
    end

    def focused_shore_point(ship,sector,kind,id)
      return if blocked_focus?(ship,sector,kind)
      @sites[sector].each_value do |target|
        next unless target.kind==kind && (!id || id==target.id)
        next if allied?(ship.seat,target.seat) || !perceived?(ship.seat,target)
        point=coastal_point(ship,target)
        return point if point
      end
      nil
    end

    def attack_destination(unit,sector,kind,id=nil)
      if coastal_sector?(unit,sector)
        return unit.sector if focused_shore_point(unit,sector,kind,id)
        return
      end
      medium=unit.medium
      candidates=[sector]
      if medium==:land
        map.adjacent(sector).each do |near|
          barrier=@barriers && @barriers[[sector,near].minmax]
          next unless barrier && barrier.sector==sector && barrier.kind==kind && (!id || barrier.id==id)
          next if allied?(unit.seat,barrier.seat) || !perceived?(unit.seat,barrier)
          candidates<<near
        end
      end
      candidates.filter_map do |s|
        routes=map.routes_to(s,medium,@teams[unit.seat])
        distance=routes && routes.last[unit.sector]
        [distance,s] if distance
      end.min&.last
    end

    def approach_attack(unit,sector,kind,id=nil)
      if coastal_sector?(unit,sector)
        point=focused_shore_point(unit,sector,kind,id)
        return point ? walk_to(unit,point) : set_order(unit,nil)
      end
      destination=attack_destination(unit,sector,kind,id)
      return false unless destination
      return move(unit,destination) unless unit.sector==destination
      if destination!=sector
        dx,dy=unit_crossing(destination,sector)
        walk_to(unit,Terrain.point(dx*49,dy*49))
      end
      true
    end
  end
end
