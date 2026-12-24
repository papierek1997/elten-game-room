# frozen_string_literal: true
module GameRoomPowerEmpires
  # Strategy 3 operates on the same roster, chart and prices as a player.
  # Counts are planning ceilings, never bonuses or extra starting assets.
  module CommanderEconomy
    private
    def stores_for(turn,resource)
      turn.units.select { |u| !u[4] && @seat.tree.list(u[1],'storable_resource_types').map(&:to_i).include?(resource) }
    end

    # A hostile neighbour need not cover a deposit beside the depot.
    # Only relax the normal exclusion for a visible, local haul. The
    # rectangle includes every possible node, store and the sector centre.
    def local_haul_safe?(turn,s,resource)
      return false unless turn.local_jobs && turn.home==s && turn.visible.include?(s) && !@enemy.key?(s)
      return turn.local_jobs[resource] if turn.local_jobs.key?(resource)
      turn.local_jobs[resource]=check_local_haul(turn,s,resource)
    end

    def check_local_haul(turn,s,resource)
      stores=stores_for(turn,resource).filter_map { |u| @seat.owned_point(u[0]) if u[2]==s }
      nodes=@seat.objects(s).filter_map { |r| r[1] if r[0]==1 && r[2]==resource && r[3]>0 }
      return false if stores.empty? || nodes.empty?
      points=(stores+nodes+[50*101+50]).map { |p| p.divmod(101) }
      x0,x1=points.map(&:first).minmax
      y0,y1=points.map(&:last).minmax
      @contact_counts.each do |other,types|
        dx=other%@seat.width-s%@seat.width
        dy=other/@seat.width-s/@seat.width
        next if dx.abs>1 || dy.abs>1 || types.empty?
        return false unless turn.visible.include?(other)
        @seat.objects(other).each do |r|
          next unless r[0]==0 && !@seat.allied?(r[2]) && kind_power(r[3]).positive?
          return false unless r[3]==:dragon
          reach=DragonGrowth::STAGES.fetch(r[11] || 0).reach
          x,y=r[4].divmod(101)
          x+=100*dx
          y+=100*dy
          # Include splash and contact tolerance. Recheck next planning pass.
          margin=((reach+1.5)*100/@seat.sector_metres).ceil
          return false if (x-x.clamp(x0,x1))**2+(y-y.clamp(y0,y1))**2<=margin**2
        end
      end
      true
    end

    def economy_sites(turn,resource)
      stores=stores_for(turn,resource).map { |u| [u,@chart.travelled(:land,u[2])] }
      candidates=@deposits.keys.filter_map do |s|
        next unless turn.island.key?(s) && @deposits[s]&.[](resource).to_i.positive? &&
          (mine_danger(s).zero? || local_haul_safe?(turn,s,resource))
        open=stores.select { |_,reach| reach.key?(s) }
        # Workers haul to the nearest store, whether or not the way is safe.
        nearest=open.map { |_,reach| reach[s] }.min if @camp_zone
        pair=open.select { |u,reach| (!nearest || reach[s]==nearest) && (@strategy<4 || economic_route_safe?(s,u[2])) }.
          min_by { |u,reach| [reach[s],@seat.unit_number(u[0]),u[0]] }
        [s,pair.last[s],pair.first[0]] if pair
      end
      (@safe_sites||={})[resource]=candidates.to_h { |s,_,_| [s,true] }
      visible=candidates.select { |s,_,_| turn.visible.include?(s) }
      visible.empty? ? candidates : visible
    end

    def economic_route_safe?(from,to,escaping:false)
      return route_clear_of_enemies?(from,to,escaping) unless @route_safety
      key=[from,to,escaping]
      @route_safety.fetch(key) { @route_safety[key]=route_clear_of_enemies?(from,to,escaping) }
    end

    def route_clear_of_enemies?(from,to,escaping)
      path=@chart.route_sectors(:land,from,to)
      !path.empty? && path.none? do |s|
        next false if escaping && s==from && from!=to
        next true if @camp_zone&.key?(s)
        @enemy.dig(s,3).to_i.positive? || @contact_counts.any? do |at,types|
          d=distance(s,at)
          d<=1 && types.any? do |kind,n|
            n.positive? && kind_power(kind).positive? && !World::WORKERS.include?(kind) &&
              (d.zero? || CommanderDevelopment::FORTIFICATIONS.include?(kind))
          end
        end
      end
    end

    # A walk to a new workplace may bend around a strong camp. Hauling, which
    # the engine routes by itself, may not: see economy_sites.
    def worker_way_safe?(from,to)
      leg=safe_leg(:land,from,to)
      !!leg && economic_route_safe?(from,leg,escaping:true)
    end

    GOLEM_STONE=Training::UNITS.fetch(:stone_golem)[4]

    def plan_quarries(turn)
      return unless turn.units.any? { |u| u[1]==:tower && !u[4] } && @seat.producer_trains?(:tower,:stone_golem)
      # Keep up to two recruits in reserve when the tower is busy.
      turn.quarries=turn.economy[:stone]<2*GOLEM_STONE ? economy_sites(turn,2) : []
    end

    def staffing_quarry?(turn)
      turn.quarries&.any? && turn.base && turn.available>0 && !turn.home_threat &&
        turn.workers.size<3 && turn.economy[:gold]>=Training::UNITS.fetch(turn.worker)[0]
    end

    def recruit_golems(turn)
      count=turn.economy[:stone]/GOLEM_STONE
      return if count.zero?
      count=[count,army_demand(turn)-turn.army.size].min unless turn.home_threat
      turn.units.each do |u|
        break if count<=0
        next unless u[1]==:tower && !u[4]
        f=@seat.factory(u[0])
        next unless f && f[:queued].zero? && !f[:training] && !f[:repeat] && !f[:research] && !f[:paused_research]
        count-=1 if @seat.order(:train_once,[u[0]],:stone_golem)==:ok
      end
    end

    # Keep one worker per useful material before balancing the surplus.
    # Prefer the existing crew so a new worker does not reset every trip.
    def quarry_roles(turn,sites)
      pool=turn.gatherers.dup
      roles={}
      order=turn.economy[:wood]>=World::BUILDINGS.fetch(turn.fort)[1] ? [0,2,1] : [0,1,2]
      order.each do |r|
        next if sites[r].empty?
        break if pool.empty?
        worker=pool.min_by do |u|
          current=u[5]&.first==:gather ? u[5][2] : @worker_destinations.dig(u[0],1)
          [current==r ? 0 : (current.nil? ? 1 : 2),u[0]]
        end
        roles[worker[0]]=r
        pool.delete(worker)
      end
      roles
    end

    def worker_target(turn)
      return 2 unless turn.base
      # Useful throughput grows with production and hauling distance; stop
      # buying miners for stockpiles we cannot currently spend.
      capacity=turn.units.count { |u| !u[4] && Training::BUILDINGS.key?(u[1]) }
      limits=[40+capacity*20,30+capacity*12]
      desired=1
      desired+=1 if turn.quarries&.any?
      2.times do |r|
        next if turn.economy[r.zero? ? :gold : :wood]>=limits[r]
        sites=economy_sites(turn,r)
        desired+=sites.sum { |s,haul,_| [[(@deposits[s][r]/20.0).ceil,3+[haul,3].min].min,0].max }
      end
      cap={easy:8,normal:16,hard:24}.fetch(@level)
      cap=[cap,5].min if (turn.sea_plan || turn.isolated) && turn.kinds.fetch(:boat,0)+turn.kinds.fetch(:air_transport,0)==0
      # Leave population for soldiers. At least two pioneers can recover a
      # small starting base, even before its first farm is complete.
      housing=turn.economy[:housing_limit] || [turn.economy[:housing],12].max
      cap=[cap,[housing/3,2].max].min
      [desired.clamp(2,cap),cap].min
    end

    def needs_worker?(turn)
      pending=turn.units.sum do |u|
        next 0 unless [turn.hall,:keep,:castle].include?(u[1]) && !u[4]
        @seat.factory(u[0])&.dig(:recruitment).to_h.fetch(turn.worker,0)
      end
      idle=turn.workers.count { |u| u[5].nil? && !@scouts.key?(u[0]) }
      turn.workers.size+pending<worker_target(turn) && (idle<2 || turn.workers.size<2) && (!turn.saving || turn.workers.size<2)
    end

    def expansion_site(turn)
      return unless expansion_funded?(turn)
      expansion_candidate(turn)
    end

    def expansion_funded?(turn)
      turn.economy[:gold]>=World::BUILDINGS.fetch(turn.hall)[0]+5
    end

    def expansion_candidate(turn)
      return unless turn.base && turn.workers.size>=3 && !turn.isolated && !turn.sea_plan
      stores=turn.units.select { |u| [turn.hall,:keep,:castle].include?(u[1]) }
      return if stores.any? { |u| u[4] } || stores.size>={easy:1,normal:2,hard:3}.fetch(@level)+(@stronghold ? CommanderStronghold::STORM_EXPANSIONS : 0)
      local=turn.island.keys.sum { |s| stores.any? { |u| distance(u[2],s)<=1 } ? @deposits[s]&.first.to_i : 0 }
      return if local>{easy:0,normal:240,hard:600}.fetch(@level)
      turn.visible.reject { |s| beside_camp?(s) }.select do |s|
        turn.island.key?(s) && @deposits[s]&.first.to_i>=80 && mine_danger(s).zero? &&
          stores.none? { |u| distance(u[2],s)<=1 } && @seat.can_build?(turn.hall,s)
      end.min_by { |s| [turn.island[s],s] }
    end

    def legacy_repairs(turn)
      repairs=turn.units.select { |u| !u[4] && World::BUILDINGS[u[1]] && u[3]<World::BUILDINGS[u[1]][3] }
      rescuers=turn.workers.count { |u| %i[repair repair_all].include?(u[5]&.first) }
      if repairs.any? && rescuers<2 && turn.gatherers.size>2 && turn.economy[:gold]>2 && turn.economy[:wood]>2
        worker=turn.gatherers.min_by { |u| [u[5] ? 1 : 0,u[0]] }
        turn.gatherers.delete(worker) if @seat.order(:repair_all,[worker[0]])==:ok
      end
    end

    def damaged_sites(turn)
      return [] if turn.workers.empty?
      previous=@rescue_sites || {}
      @rescue_sites={}
      turn.units.filter_map do |u|
        next unless World::BUILDINGS.key?(u[1]) && !u[4]
        health=@seat.repair_condition(u[0])
        next unless health
        @rescue_sites[u[0]]=true if health<0.3 || previous[u[0]] && health<0.5
        [u,health]
      end
    end

    def repair_reserve(turn,stock)
      # Reserve only purchases that could restore production. An existing
      # foundation or paid recruit has already consumed its materials.
      return World::BUILDINGS.fetch(turn.hall).first(2) unless turn.base || turn.kinds[turn.hall]
      gold=wood=0
      if turn.workers.size<3 && turn.base && !@seat.factory(turn.base[0])&.dig(:recruitment).to_h.key?(turn.worker)
        gold,wood=Training::UNITS.fetch(turn.worker).first(2)
      end
      if stock[:housing]<=stock[:reserved]+stock[:in_use] &&
          stock[:housing]<stock.fetch(:housing_limit,128) && !turn.units.any? { |u| u[1]==turn.farm && u[4] }
        g,w=World::BUILDINGS.fetch(turn.farm)
        gold+=g
        wood+=w
      end
      [gold,wood]
    end

    # Repair-all could silently switch to a different, besieged building.
    # Pick a specific site and recheck the route on each planning pass.
    def assign_safe_repairs(turn)
      busy=turn.workers.select { |u| u[5]&.first==:repair }
      pool=busy+turn.gatherers
      return if pool.empty?
      sites=turn.repair_sites || damaged_sites(turn)
      return if sites.empty? && busy.empty?
      stock=@seat.summary
      reserve=repair_reserve(turn,stock)
      # Bound the expense through the next decision, including both workers.
      # Leave two people on the economy when possible. A lone miner with
      # work to do may interrupt it for a rescue, then resumes at 50%.
      slots=(pool.size-2).clamp(1,2)
      steps=(@interval*250+299)/300
      scarce=pool.size==1 && reserve[0]>0 && !turn.exhausted &&
        (stock[:gold]<2*Training::UNITS.fetch(turn.worker)[0] || stock[:wood]<World::BUILDINGS.fetch(turn.farm)[1])
      sites=sites.select { |site,_| @rescue_sites[site[0]] } if scarce
      safe={}
      planned=[]
      # Stabilize critical sites to 50% before routine maintenance. Keep
      # existing crews together and protect two miners when numbers permit.
      sites.sort_by! do |u,health|
        [@rescue_sites[u[0]] ? 0 : 1,busy.any? { |v| v[5][1]==u[0] } ? 0 : 1,health,u[0]]
      end
      sites+=sites.first(1) if slots==2
      sites.each do |site,_|
        break if slots.zero?
        next unless @seat.repairs_funded?(planned+[site[0]],reserve,steps)
        routes=safe[site[2]]||={}
        worker=pool.select do |u|
          routes.fetch(u[2]) { routes[u[2]]=economic_route_safe?(u[2],site[2]) }
        end.min_by do |u|
          [u[5]==[:repair,site[0]] ? 0 : 1,@chart.travelled(:land,u[2])[site[2]],u[5] ? 1 : 0,u[0]]
        end
        next unless worker
        next unless worker[5]==[:repair,site[0]] || @seat.order(:repair,[worker[0]],site[0])==:ok
        planned << site[0]
        pool.delete(worker)
        turn.gatherers.delete(worker)
        slots-=1
      end
      # A closed route, newly seen enemy or empty treasury must not strand
      # a worker. Normal gathering and shelter decisions can run immediately.
      (busy & pool).each do |u|
        turn.gatherers << u if @seat.order(:stop,[u[0]])==:ok
      end
    end

    def assign_economy(turn)
      gold_jobs=economy_sites(turn,0)
      plan_shuttles(turn,gold_jobs)
      turn.exhausted=turn.economy[:gold]<Training::UNITS.fetch(turn.foot)[0] && gold_jobs.empty?
      turn.exhausted=false if turn.quarries && (!turn.quarries.empty? || turn.economy[:stone]>=GOLEM_STONE)
      last_stand=turn.exhausted && turn.army.empty? && (!@pace || turn.tick>=@pace.first) && !turn.sea_plan && !turn.isolated
      turn.workers.each { |u| @scouts.delete(u[0]) } if last_stand
      turn.gatherers=turn.workers.reject do |u|
        u==turn.builder || @scouts.key?(u[0]) || %i[build embark aboard repair repair_all].include?(u[5]&.first)
      end
      turn.militia=[]
      if last_stand
        turn.militia=turn.gatherers.dup
        turn.gatherers-=turn.militia
      end
      if @strategy>=10
        assign_safe_repairs(turn)
      else
        legacy_repairs(turn)
      end
      sites=[gold_jobs,economy_sites(turn,1)]
      sites<<turn.quarries if turn.quarries
      keep_worker_trips(turn,sites)
      roles=quarry_roles(turn,sites) if turn.quarries
      assigned=assigned_gatherers(turn)
      priority=if turn.economy[:wood]>turn.economy[:gold]*2+30 && sites[0].any?
        0
      elsif turn.economy[:gold]>turn.economy[:wood]*2+40 && sites[1].any?
        1
      end
      # Siege engines are paid mostly in gold. Stop felling once it waits.
      stocked=@stronghold && priority==0 && turn.economy[:wood]>=CommanderStronghold::STORM_TIMBER
      turn.gatherers.each_with_index do |u,i|
        job=u[5]
        role=roles && roles[u[0]]
        if role && (trip=@worker_destinations[u[0]]) && trip[1]!=role
          assigned[trip]-=1
          @worker_destinations.delete(u[0])
        end
        if (trip=@worker_destinations[u[0]])
          follow_worker_trip(turn,u,trip)
          next
        end
        rebalance=priority && job&.first==:gather && job[2]!=priority &&
          assigned.sum { |(_s,r),n| r==priority ? n : 0 }<(turn.gatherers.size*(stocked ? 1.0 : 2.0/3)).ceil
        rebalance=job[2]!=role if role && job&.first==:gather
        if job&.first==:gather && turn.visible.include?(job[1]) &&
            @deposits[job[1]][job[2]].to_i.positive? && !rebalance &&
            (mine_danger(job[1]).zero? || local_haul_safe?(turn,job[1],job[2])) &&
            (@strategy<4 || sites[job[2]]&.any? { |v| v[0]==job[1] } && economic_route_safe?(u[2],job[1],escaping:true))
          next
        end
        assigned[[job[1],job[2]]]-=1 if job&.first==:gather
        resource=role || (rebalance || stocked ? priority : (turn.economy[:wood]*2<turn.economy[:gold] || i%3==1 ? 1 : 0))
        reach=@chart.travelled(:land,u[2])
        goal=worker_resource_goal(u,sites,assigned,resource,reach)
        if goal
          leg=safe_leg(:land,u[2],goal[0])
          if turn.visible.include?(goal[0]) && leg==goal[0]
            # The same order again would restart the extraction on every
            # pass, and a slow planner cadence would never see a load.
            @seat.order(:work,[u[0]],goal) unless @neutral_goal && job==[:gather,*goal]
          elsif leg && @seat.order(:scout,[u[0]],leg)==:ok
            # Remembered deposits are leads, not live resource information.
            # Walk into sight before issuing the ordinary work command.
            @worker_destinations[u[0]]=goal
          end
        elsif @strategy>=4
          shelter_worker(turn,u,job,reach)
        elsif job&.first==:gather && !mine_danger(job[1]).zero?
          @seat.order(:scout,[u[0]],turn.home)
        end
      end
    end

    def keep_worker_trips(turn,sites)
      @worker_destinations||={}
      @worker_destinations.select! do |id,(s,r)|
        worker=turn.gatherers.find { |u| u[0]==id }
        # A deposit that comes into view elsewhere hides the remembered ones
        # from sites. It must not call back workers already on their way.
        known=@neutral_goal ? @safe_sites.dig(r,s) : sites[r]&.any? { |v| v[0]==s }
        worker && known && (@strategy<4 || worker_way_safe?(worker[2],s))
      end
    end

    def follow_worker_trip(turn,u,trip)
      leg=safe_leg(:land,u[2],trip[0])
      if turn.visible.include?(trip[0]) && leg==trip[0]
        @seat.order(:work,[u[0]],trip)
        @worker_destinations.delete(u[0])
      else
        @seat.order(:scout,[u[0]],leg) unless !leg || u[5]==[:scout,leg]
      end
    end

    # Gatherers already working or heading to each [sector, resource].
    def assigned_gatherers(turn)
      assigned=Hash.new(0)
      turn.gatherers.each do |u|
        job=u[5]
        assigned[[job[1],job[2]]]+=1 if job&.first==:gather
        assigned[@worker_destinations[u[0]]]+=1 if @worker_destinations.key?(u[0])
      end
      assigned
    end

    def worker_resource_goal(unit,sites,assigned,resource,reach)
      (resource==2 ? [2,0,1] : [resource,1-resource]).each do |r|
        candidate=sites[r].select { |s,_,_| reach.key?(s) && (@strategy<4 || worker_way_safe?(unit[2],s)) }.min_by do |s,haul,store|
          [haul+assigned[[s,r]],reach[s],@seat.unit_number(store),store,s]
        end
        next unless candidate
        goal=[candidate.first,r]
        assigned[goal]+=1
        return goal
      end
      nil
    end

    def shelter_worker(turn,unit,job,reach)
      exposed=!economic_route_safe?(unit[2],unit[2])
      if @strategy>=5 && !exposed
        # A completed peaceful retreat keeps its :scout order. Do not
        # turn arrival at shelter into another trip away from it.
        retreating=job&.first==:scout && job[1]!=unit[2] && economic_route_safe?(unit[2],job[1])
        @seat.order(:stop,[unit[0]]) if !retreating && %i[gather scout].include?(job&.first)
        return
      end
      return unless exposed || %i[gather scout].include?(job&.first)
      safe=([turn.home]+Array(@chart.exits[unit[2]])).uniq.select do |s|
        s!=unit[2] && reach.key?(s) && economic_route_safe?(unit[2],s,escaping:true)
      end.min_by { |s| [distance(s,turn.home),reach[s],s] }
      if safe
        @seat.order(:scout,[unit[0]],safe) unless job==[:scout,safe]
      elsif %i[gather scout].include?(job&.first)
        @seat.order(:stop,[unit[0]])
      end
    end

    def army_demand(turn)
      known=@contact_counts.values.map { |h| h.sum { |k,n| CommanderDevelopment::FORTIFICATIONS.include?(k) ? n*4 : n } }.max.to_i
      base={easy:6,normal:12,hard:18}.fetch(@level)
      base+=ordinary_forts(turn).sum { |u| World::TRANSPORT.fetch(u[1],0) } if @level==:hard
      # A standing population target must not prevent the reinforcements
      # that are explicitly required before a failed expedition can retry.
      base=[base,turn.army.size+4].max if @operations.values.any? { |op| %i[retreat waiting].include?(op[:state]) }
      [base,known*2+2].max.clamp(2,turn.economy[:housing_limit] || 128)
    end
  end
end
