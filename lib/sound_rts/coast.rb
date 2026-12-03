# frozen_string_literal: true
module GameRoomRTS
  module Coast
    def shores(seat,s,omniscient:false)
      return [] unless omniscient || visible?(seat,s)
      map.adjacent(s).select do |other|
        (omniscient || @observing[seat] || @explored[@teams[seat]].key?(other)) && shore_between?(s,other)
      end
    end

    private
    def shore_between?(a,b)
      return false unless map.sector?(a) && map.sector?(b) && map.adjacent(a).include?(b)
      return false unless map.height_at(a).zero? && map.height_at(b).zero?
      [a,b].any? { |s| map.occupiable?(s,:water) && !map.occupiable?(s,:land) } &&
        [a,b].any? { |s| map.occupiable?(s,:land) && !map.occupiable?(s,:water) }
    end
    def shore_destination(u,pair)
      medium=World::TROOPS[u.kind]&.last==:water ? :water : :land
      s=pair.find { |v| map.occupiable?(v,medium) }
      other=pair.find { |v| v!=s }
      dx,dy=unit_crossing(s,other)
      [s,Terrain.point(dx*48,dy*48)]
    end
    def boarding_distance(ship,u)
      sx,sy=ship.plot.divmod(101); ux,uy=u.plot.divmod(101)
      dx=(ship.sector%map.width-u.sector%map.width)*100+sx-ux
      dy=(ship.sector/map.width-u.sector/map.width)*100+sy-uy
      dx*dx+dy*dy
    end
  end
end
