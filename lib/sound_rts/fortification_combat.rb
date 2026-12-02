# frozen_string_literal: true
module GameRoomRTS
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

    def attack_destination(unit,sector,kind,id=nil)
      medium=World::TROOPS.fetch(unit.kind).last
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
