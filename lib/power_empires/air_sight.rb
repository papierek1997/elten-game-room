# frozen_string_literal: true

module GameRoomPowerEmpires
  module AirSight
    ARCHER_DETECTION_METRES=7

    # Old handovers and mission saves replay their original detector rules.
    # Initial aircraft can already be present before the first order.
    def legacy_air_sight!
      raise ArgumentError,'battle already running' unless @tick.zero?
      return if @legacy_air_sight
      planes=@entities.values.select { |u| u.medium==:air && u.kind!=:dragon && !u.aboard }
      planes.each do |u|
        visibility(u.seat,u.sector,-1,u.kind,u.medium)
        unit_detector(u,-1)
      end
      @legacy_air_sight=true
      planes.each do |u|
        visibility(u.seat,u.sector,1,u.kind,u.medium)
        unit_detector(u,1)
      end
    end

    private

    # Register only on sector or ownership changes. References keep the
    # position current while a plane moves within the same sector.
    def unit_detector(u,delta,s=u.sector,seat=u.seat)
      # Generic detectors also expose dark archers and adjacent sectors.
      # Count destroyers separately, including escorts supplied by allies.
      if u.kind==:destroyer && @destroyer_sonar
        ships=(@destroyer_sonar[@teams[seat]]||=Hash.new(0))
        ships[s]+=delta
        ships.delete(s) if ships[s].zero?
        return
      end
      if @legacy_air_sight || (u.kind!=:air_transport && u.kind!=:gunship)
        detector(seat,s,delta) if @tree.property(u.kind,'is_a_detector','0')=='1'
        return
      end
      scouts=@air_scouts.fetch(@teams[seat])
      air_footprint(s).each do |target,dx,dy|
        if delta.positive?
          (scouts[target]||={})[u.id]=[u,dx,dy]
        else
          rows=scouts.fetch(target)
          rows.delete(u.id)
          scouts.delete(target) if rows.empty?
        end
      end
    end

    def air_footprint(s)
      @air_footprints[s] ||= begin
        # A six-metre sector can lie entirely between observer and target.
        span=ARCHER_DETECTION_METRES.div(map.sector_width)+1
        y,x=s.divmod(map.width)
        rows=[]
        (-span..span).each do |dy|
          (-span..span).each do |dx|
            target=map.locate(x+dx,y+dy)
            next unless target && map.types[target]!=:cave
            rows<<[target,dx*100,dy*100]
          end
        end
        rows
      end
    end

    def detected_by_aircraft?(team,s,point,kind)
      rows=@air_scouts[team][s]
      return false unless rows && point
      if kind!=:dark_archer
        # Transports retain their old submarine coverage: here and the
        # four cardinal neighbours. Gunships do not acquire sonar.
        return rows.each_value.any? { |u,dx,dy| u.kind==:air_transport && dx.abs+dy.abs<=100 }
      end
      x,y=point.divmod(101)
      side=map.sector_width
      rows.each_value do |u,dx,dy|
        rx=(x+dx-u.plot.div(101))*side
        ry=(y+dy-u.plot%101)*side
        return true if rx*rx+ry*ry<=(ARCHER_DETECTION_METRES*100)**2
      end
      false
    end
  end
end
