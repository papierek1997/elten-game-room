# frozen_string_literal: true
module GameRoomPowerEmpires
  module Coast
    def shores(seat,s,omniscient:false)
      return [] unless valid_seat?(seat) && map.sector?(s)
      # The coastline is static. Knowing one side alone must not reveal
      # whether the unexplored neighbour offers a landing.
      charted=omniscient || @charting[seat]
      explored=@explored[@teams[seat]]
      return [] unless charted || explored.key?(s)
      map.adjacent(s).select do |other|
        (charted || explored.key?(other)) && shore_between?(s,other)
      end
    end

    private
    def shore_between?(a,b)
      return false unless map.sector?(a) && map.sector?(b) && map.adjacent(a).include?(b)
      Terrain.shore_pair?(map.shore_mask(a),map.shore_mask(b))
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
