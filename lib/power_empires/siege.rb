# frozen_string_literal: true

module GameRoomPowerEmpires
  # Only an explicit order to a field catapult grants siege range. The
  # referee chooses the position, times both transitions and owns the alarm.
  module Siege
    SETUP_TICKS = 32
    PACK_TICKS = 16
    RANGE_METRES = 16

    private

    def begin_siege(seat,units,target)
      return :selection unless units.all? { |u| u.kind==:catapult && !u.aboard }
      return :no_target unless target.is_a?(Array) && target.size==3
      sector,kind,id=target
      return :no_target unless map.sector?(sector) && World::BUILDINGS.key?(kind) && id.is_a?(Integer) &&
        visible?(seat,sector) && (v=@sites[sector][id]) && v.kind==kind && !allied?(seat,v.seat) && perceived?(seat,v)
      # No per-tick search. One set of firing positions per group and target.
      positions=siege_positions(v,@teams[seat])
      plans={}
      units.each do |u|
        plans[u.sector] ||= siege_destination(u.sector,sector,positions)
        return :route unless plans[u.sector]
      end
      units.each do |u|
        next if u.order&.first==:siege && u.order[1,3]==target
        dest,point=plans.fetch(u.sector)
        set_order(u,[:siege,sector,kind,id,dest,point,nil])
        start_siege_setup(u) if u.sector==dest && u.plot==point && u.ready<=@tick
      end
      :ok
    end

    # Restrict both axes separately. A short physical distance never permits
    # a shot through an intervening sector or across a wrapped map edge.
    def siege_positions(v,team)
      col,row=v.sector%map.width,v.sector/map.width
      x,y=v.plot.divmod(101)
      positions=[]
      (-1..1).each do |dx|
        (-1..1).each do |dy|
          s=map.locate(col+dx,row+dy)
          next unless s && map.occupiable?(s,:land)
          point,distance=siege_point(x-dx*100,y-dy*100)
          next unless point
          routes=map.routes_to(s,:land,team)
          positions << [s,point,distance,routes]
        end
      end
      positions
    end

    # Intersect a 16 m circle with each column of the sector. Only the two
    # endpoints can maximize range. Use exact squared metres, with no extra
    # contact margin, longbow research or elevation bonus.
    def siege_point(tx,ty)
      radius2=(100*RANGE_METRES)**2/(map.sector_width**2)
      best=nil
      far=-1
      0.upto(100) do |x|
        xx=(tx-x)**2
        next if xx>radius2
        reach=Integer.sqrt(radius2-xx)
        low=[0,ty-reach].max
        high=[100,ty+reach].min
        next if low>high
        y=(low-ty).abs>(high-ty).abs ? low : high
        d=xx+(ty-y)**2
        next if d<=far
        best=x*101+y
        far=d
      end
      [best,far] if far>=@weapons.fetch(:catapult).min**2
    end

    def siege_destination(origin,target,positions)
      # Stay on this side of the target. Prefer a position outside ordinary
      # garrison range, then the shortest approach and the farthest shot.
      position=positions.filter_map do |s,point,d,routes|
        flow,cost=routes
        next unless cost[origin]
        if origin!=target && s!=target && cost[target] && cost[origin]>cost[target]
          at=origin
          at=flow[at] while cost[at]>cost[target]
          next if at==target
        end
        covered=d*map.sector_width**2 < 1450**2
        [[covered ? 1 : 0,covered ? -d : cost[origin],covered ? cost[origin] : -d,s],s,point]
      end.min
      position&.drop(1)
    end

    def start_siege_setup(u)
      u.order[6]=@tick+SETUP_TICKS
    end

    def siege_work(u)
      _,sector,kind,id,dest,point,ready=u.order
      if visible?(u.seat,sector)
        v=@sites[sector][id]
        return set_order(u,nil) unless v && v.kind==kind && !allied?(u.seat,v.seat) && perceived?(u.seat,v)
      end
      if ready
        return if @legacy_order_rules || u.sector==dest && u.plot==point
        u.order[6]=nil # pushed off its firing point, for example by fire
      end
      if u.sector!=dest
        unless move(u,dest)
          set_order(u,nil)
          notice(u.seat,:queue_failed,sector,u.kind)
        end
        return
      end
      start_siege_setup(u) if walk_to(u,point)
    end

    def end_siege(u)
      return unless u.order[6]
      u.engaged_id=u.engaged_until=nil
      u.packing_until=@tick+PACK_TICKS
      u.ready=[u.ready,u.packing_until].max
      u.attack_at=[u.attack_at,u.ready].max
    end

    def siege_victim(u)
      _,sector,kind,id,dest,point,ready=u.order
      return unless ready && @tick>=ready && !u.aboard && u.sector==dest && u.plot==point
      return unless visible?(u.seat,sector)
      v=@sites[sector][id]
      return unless v && v.kind==kind && !allied?(u.seat,v.seat) && perceived?(u.seat,v)
      dx=sector%map.width-u.sector%map.width
      dy=sector/map.width-u.sector/map.width
      return if dx.abs>1 || dy.abs>1
      x,y=point.divmod(101)
      tx,ty=v.plot.divmod(101)
      d=(tx+100*dx-x)**2+(ty+100*dy-y)**2
      v if d>=@weapons.fetch(:catapult).min**2 && d*map.sector_width**2<=(100*RANGE_METRES)**2
    end

    def siege_alerts(seat,sector,shots,first_attack)
      @siege_history ||= {}
      shots.each do |(id,origin),victim|
        key=[seat,id,origin]
        previous=@siege_history[key]
        @siege_history[key]=@tick
        next if previous && @tick-previous<=32
        notice(seat,:siege_alert,sector,[victim.kind,victim.unit_number,origin],victim.plot,first_attack:first_attack)
        first_attack=false
      end
    end
  end
end
