# frozen_string_literal: true
module GameRoomPowerEmpires
  module FleetRetreat
    private
    def fleet_threat(ship,sector)
      return nil unless visible?(ship.seat,sector)
      (-1..1).sum do |dy|
        (-1..1).sum do |dx|
          s=map.locate(sector%map.width+dx,sector/map.width+dy)
          next 0 unless s && visible?(ship.seat,s)
          @sites[s].each_value.sum { |v| fleet_threat_from(v,ship,sector) }
        end
      end
    end

    def fleet_threat_from(v,ship,sector)
      weapon=active_weapon(v)
      return 0 unless weapon && !v.unfinished && perceived?(ship.seat,v)
      return 0 if !@legacy_order_rules && abandoned_target_ignored?(v,@teams[ship.seat],false)
      return 0 if World::TROOPS[ship.kind].last==:air && !weapon.air
      x,y=v.plot.divmod(101)
      px,py=(sector==ship.sector ? ship.plot : Terrain::CENTER).divmod(101)
      distance=((sector%map.width-v.sector%map.width)*100+px-x)**2+
        ((sector/map.width-v.sector/map.width)*100+py-y)**2
      reach=weapon.max+@contact_margin+(weapon.ballistic ? [elevation(v,v.sector)-elevation(ship,sector),0].max*@metre : 0)
      return 0 unless distance.between?(weapon.min**2,reach**2)
      power=hit_damage(v,ship,weapon.power)*4/weapon.period
      power*(allied?(ship.seat,v.seat) ? -1 : 1)
    end

    def safer_sector(ship)
      medium=World::TROOPS.fetch(ship.kind).last
      here=fleet_threat(ship,ship.sector).to_f
      map.adjacent(ship.sector).filter_map do |s|
        threat=fleet_threat(ship,s)
        next unless threat && threat<here && map.occupiable?(s,medium) && map.next_step(ship.sector,s,medium,@teams[ship.seat])
        [threat,s]
      end.min&.last
    end

    def defensive_cast_retreat(ship)
      if (retreat=@cast_retreat[ship.id])
        destination,origin,threat=retreat
        if ship.sector!=destination
          move(ship,destination); return true
        end
        current=fleet_threat(ship,origin)
        return true unless current && current<=threat*0.7
        @cast_retreat.delete(ship.id)
        return false
      end
      return false unless ship.stance==:defensive
      threat=fleet_threat(ship,ship.sector).to_f
      return false unless threat>0 && threat*6>=ship.hp
      dest=safer_sector(ship)
      return false unless dest
      @cast_retreat[ship.id]=[dest,ship.sector,threat]
      notice(ship.seat,:retreat,ship.sector,ship.kind)
      move(ship,dest)
      true
    end

    def fire_panic(ship)
      return unless World::TROOPS.key?(ship.kind) && !@panic.key?(ship.id)
      @panic[ship.id]=true
      notice(ship.seat,:panic,ship.sector,ship.kind)
    end

    def advance_panics
      @panic.keys.each do |id|
        ship=@entities[id]
        unless ship && @fires.dig(id,:level)==3
          @panic.delete(id); next
        end
        dest=safer_sector(ship)
        move(ship,dest) if dest
      end
    end
  end
end
