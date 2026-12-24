# frozen_string_literal: true
module GameRoomPowerEmpires
  module CommanderTactics
    private
    def field_unit?(u)
      !u[4] && !%i[aboard embark refit].include?(u[5]&.first)
    end

    def scout_front(turn)
      return if @level==:easy || turn.tick<(@level==:hard ? 120 : 240)
      living=turn.units.to_h { |u| [u[0],u] }
      @scouts.delete_if { |id,_| !living[id] || !field_unit?(living[id]) }
      @scout_cooldown.delete_if { |_s,t| t<=turn.tick }
      desired=@level==:hard && turn.units.size>=12 ? 2 : 1
      if @strategy>=4
        desired=@level==:hard && turn.units.count { |u| World::TROOPS.key?(u[1]) }>=12 ? 2 : 1
        # Two living workers belong to the economy, even after a raid has
        # killed the gatherers. Recall existing scouts as well as limiting new ones.
        worker_scouts=@scouts.keys.select { |id| World::WORKERS.include?(living.fetch(id)[1]) }.sort
        allowance=[turn.workers.count { |u| field_unit?(u) }-2,0].max
        worker_scouts.drop(allowance).each { |id| release_scout(id,living) }
        # A small flying force is the only way across a chasm. Once it has
        # found a settlement, do not consume its summons' lifetime scouting
        # unrelated corners while the assault waits for enough firepower.
        reserve_flight=@enemy.values.any? { |e| e[1] } &&
          turn.units.count { |u| field_unit?(u) && World::TROOPS[u[1]]&.last==:air }<=4
        if reserve_flight
          @scouts.keys.select { |id| World::TROOPS[living.fetch(id)[1]]&.last==:air }.each { |id| release_scout(id,living) }
        end
      end
      candidates=turn.units.select do |u|
        field_unit?(u) && World::TROOPS[u[1]] && !%i[catapult priest mage necromancer boat air_transport destroyer battleship submarine].include?(u[1]) &&
          (u[5].nil? || u[5]&.first==:scout) && !@scouts.key?(u[0]) && @scout_rest&.[](u[0]).to_i<=turn.tick && !(@stronghold && (u[1]==:gunship || storming?(u))) &&
          (!World::WORKERS.include?(u[1]) || turn.workers.size>1) &&
          (!reserve_flight || World::TROOPS[u[1]].last!=:air) &&
          @operations.values.none? { |op| %i[attack retreat].include?(op[:state]) && op[:ids].include?(u[0]) }
      end.sort_by { |u| [World::WORKERS.include?(u[1]) ? 1 : 0,World::TROOPS[u[1]][4],u[0]] }
      # An available flyer can reveal another island or look past a guarded
      # choke. Keeping the original ground worker forever hides that route.
      if candidates.any? { |u| World::TROOPS[u[1]].last==:air } &&
          @scouts.any? && @scouts.keys.all? { |id| World::TROOPS[living.fetch(id)[1]].last==:land }
        id=@scouts.keys.first
        @strategy>=4 ? release_scout(id,living) : @scouts.delete(id)
        candidates.sort_by! { |u| [World::TROOPS[u[1]].last==:air ? 0 : 1,u[0]] }
      end
      candidates.each do |u|
        break if @scouts.size>=desired
        if @strategy>=4 && World::WORKERS.include?(u[1])
          assigned=@scouts.keys.count { |id| World::WORKERS.include?(living.fetch(id)[1]) }
          next if assigned>=allowance
        end
        @scouts[u[0]]=nil
      end
      @scouts.each do |id,goal|
        u=living.fetch(id); medium=World::TROOPS[u[1]].last
        reach=@chart.travelled(medium,u[2])
        danger=mine_danger(u[2]).positive? || @enemy.key?(u[2])
        if danger
          @scout_cooldown[u[2]]=turn.tick+240
          safe=reach.keys.reject { |s| @enemy.key?(s) || mine_danger(s).positive? }.
            min_by { |s| [distance(s,turn.home),reach[s],s] }
          goal=safe || turn.home
        elsif goal && u[2]!=goal && reach.key?(goal) && !@enemy.key?(goal) && u[5]&.first==:scout &&
            u[5][1]==safe_leg(medium,u[2],goal)
          next
        else
          # Easy commanders never scout (see the guard at the top).
          radius=@seat.width+@seat.height
          choices=@chart.frontier(reach,medium).reject { |s| s==u[2] || @scout_cooldown.key?(s) || !safe_leg(medium,u[2],s) ||
            @enemy.key?(s) || mine_danger(s).positive? || distance(s,turn.home)>radius || @scouts.values.include?(s) }
          # Revisiting a remembered front refreshes intelligence, without
          # reading hidden entities or idling on an enemy's town centre.
          choices=reach.keys.select { |s| s!=u[2] && @chart.seen[s].to_i<turn.tick-240 && safe_leg(medium,u[2],s) &&
            distance(s,turn.home)<=radius && !@scout_cooldown.key?(s) && mine_danger(s).zero? && !@enemy.key?(s) } if choices.empty?
          goal=@objectives.empty? ? nil : scout_objective(u,reach,choices)
          goal||=choices.min_by { |s| [@chart.age(s)<0 ? 0 : 1,@level==:hard ? @chart.age(s) : reach[s],reach[s],s] }
          goal||=turn.home
        end
        @scouts[id]=goal
        leg=safe_leg(medium,u[2],goal) || goal
        next if u[5]==[:scout,leg]
        # :busy only means this pass used its orders. A refusal means the
        # chart promised a route the world denies, e.g. through a closed gate.
        next if %i[ok busy].include?(@seat.order(:scout,[id],leg))
        refuse_scout(id,goal,turn)
      end
    end

    def refuse_scout(id,goal,turn)
      @scouts[id]=nil
      return @scout_cooldown[goal]=turn.tick+240 unless goal==turn.home
      return if @strategy<15
      # Even the way home is closed. Give the place to another scout.
      (@scout_rest||={})[id]=turn.tick+240
      @scouts.delete(id)
    end

    def scout_objective(unit,reach,choices)
      targets=@objectives.filter_map do |s,_,mode|
        next if @scout_cooldown.key?(s) || @enemy.key?(s) || mine_danger(s).positive?
        next if mode=='power' && World::WORKERS.include?(unit[1])
        next if @scouts.any? { |id,goal| id!=unit[0] && goal==s }
        s
      end
      return if targets.empty?
      # Stay on a hold point. A plain entry still requires crossing the border.
      at=unit[2]
      return at if targets.include?(at) && @objectives.any? { |s,_,mode| s==at && mode=='hold' }
      direct=targets.select { |s| s!=at && reach.key?(s) }.min_by { |s| [reach[s],s] }
      return direct if direct
      choices.min_by { |s| [@chart.age(s)<0 ? 0 : 1,targets.map { |t| distance(s,t) }.min,reach[s],s] }
    end

    # Reserve one detachment only after home defence and opening restrictions.
    # A scout already holding an uncontested objective needs no escort.
    def send_claim_party(army,tick)
      troops=army.select do |u|
        World::TROOPS[u[1]].last==:land && !World::WORKERS.include?(u[1]) && kind_power(u[1]).positive? &&
          [nil,:advance,:hold].include?(u[5]&.first)
      end
      return army if troops.empty?
      options=@objectives.filter_map do |s,number,mode,value|
        threat=hostile_power(s)
        next if threat.zero? && @scouts.value?(s) && mode!='power'
        near=troops.filter_map do |u|
          steps=@chart.travelled(:land,u[2])[s]
          [steps,u[0],u] if steps && (steps>0 || mode)
        end.sort_by { |d,id,_| [d,id] }
        next if near.empty?
        required=threat*(mode=='power' ? [value/100.0,1.1].max : 1.1)
        party=[]
        power=0.0
        near.each do |_,_,u|
          party<<u
          power+=force_power([u],s)
          break if power.positive? && power>=required
        end
        [near.first[0],s,number,party] if power.positive? && power>=required
      end
      return army if options.empty?
      _,goal,_,party=options.min_by { |d,s,n,_| [d,s,n] }
      stationed,moving=party.partition { |u| u[2]==goal }
      stationed.reject { |u| u[5]==[:hold] }.each_slice(64) { |group| @seat.order(:hold,group.map(&:first)) }
      moving.group_by { |u| u[2] }.each_value { |group| march(group,goal,tick) }
      army-party
    end

    def release_scout(id,living)
      @scouts.delete(id)
      @seat.order(:stop,[id]) if living[id]&.[](5)&.first==:scout
    end

    def kind_power(kind)
      @power ||= {}
      @power[kind] ||= begin
        tree=@seat.tree
        hp=tree.property(kind,'hp_max',1).to_f
        damage=tree.property(kind,'damage',0).to_f
        cooldown=[tree.property(kind,'cooldown',1).to_f,0.25].max
        range=tree.property(kind,'range',0).to_f
        # Durability and sustained damage, not just the head count.
        damage.positive? ? Math.sqrt(hp)*damage/cooldown*(range>=2 ? 1.25 : 1) : 0.0
      end
    end

    def hostile_power(sector,medium=nil)
      @contact_counts.fetch(sector,{}).sum do |kind,n|
        next 0 if medium==:air && !@seat.tree.list(kind,'target_types').include?('air')
        kind_power(kind)*n
      end
    end

    def force_power(units,goal=nil)
      fortified=goal && @contact_counts.fetch(goal,{}).keys.any? { |k| CommanderDevelopment::FORTIFICATIONS.include?(k) }
      ships=goal && @contact_counts.fetch(goal,{}).keys.any? { |k| FleetRules::SHIPS.include?(k) }
      # Known technologies change only between world ticks. Evaluating the
      # whole tree for every candidate sector is costly on the host.
      unless @known_tick && @known_tick==@planning_tick
        @known_tick,@known_tech=@planning_tick,@seat.technologies[:known]
      end
      known=@known_tech
      incendiary=known.include?(:incendiary)
      if @strength_tech!=known
        @strength_tech=known.dup; @strength_boosts={}
      end
      units.sum do |u|
        health=[u[3]/@seat.tree.property(u[1],'hp_max',1).to_f,1.0].min
        factor=1.0
        if %i[archer skeleton guard].include?(u[1]) && !incendiary
          factor=0.2 if fortified
          factor=0.0 if ships
        end
        boosted=@strength_boosts[u[1]] ||= begin
          damage=@seat.tree.property(u[1],'damage',0).to_f
          skills=@seat.tree.list(u[1],'can_use')
          extra=known.include?(:shafts) && skills.include?(:shafts) ? 1.5 : 0
          extra+=@seat.tree.property(u[1],'damage_bonus',0).to_f if known.include?(:steel) && skills.include?(:steel)
          damage.positive? ? kind_power(u[1])*(damage+extra)/damage : 0.0
        end
        boosted*health*factor
      end
    end

    def retreat_to(units,goal)
      units.group_by { |u| safe_leg(World::TROOPS[u[1]].last,u[2],goal) || goal }.each do |leg,group|
        group.reject { |u| u[5]==[:scout,leg] }.each_slice(64) { |batch| @seat.order(:scout,batch.map(&:first),leg) }
      end
    end

    def ground_incursion?(turn)
      @contact_counts.any? do |s,types|
        distance(s,turn.home)<=1 && types.any? { |k,n| n>0 && World::TROOPS[k]&.last==:land && !World::WORKERS.include?(k) }
      end
    end

    def deploy_adaptive(turn)
      army=(turn.army+turn.militia).select { |u| field_unit?(u) && !@scouts.key?(u[0]) && !@garrison_orders&.key?(u[0]) }
      settlements=turn.units.select { |u| World::BUILDINGS.key?(u[1]) }.map { |u| u[2] }.uniq
      threatened=settlements.select { |s| @enemy.dig(s,3).to_i.positive? }
      defenders={}
      # Idle groups always answer a raid. An army in the middle of an
      # assault returns only while the raid outweighs the defence already
      # sent, so a single cheap raider cannot pin the whole force at home.
      attacking=@operations.each_value.select { |op| op[:state]==:attack }.flat_map { |op| op[:ids] }.to_h { |id| [id,true] }
      needed=threatened.to_h { |s| [s,hostile_power(s)*1.5] }
      plans=army.group_by { |u| [World::TROOPS[u[1]].last,u[2]] }.filter_map do |(medium,at),group|
        reach=@chart.travelled(medium,at)
        target=threatened.select { |s| reach.key?(s) }.min_by { |s| [reach[s],s] }
        [at,group,target,group.any? { |u| attacking[u[0]] } ? 1 : 0,reach[target]] if target
      end
      plans.sort_by { |at,group,target,busy,steps| [busy,steps,at,group.first[0]] }.each do |at,group,target,busy,_steps|
        next if busy==1 && needed[target]<=0
        needed[target]-=force_power(group)
        group.each { |u| defenders[u[0]]=true }
        if at==target
          waiting=group.select { |u| u[5]&.first==:scout }
          waiting.each_slice(64) { |batch| @seat.order(:advance,batch.map(&:first),target) }
        else
          march(group,target,turn.tick)
        end
      end
      # Reconnaissance has already run, but no expedition starts early.
      return if @pace && turn.tick<@pace.first
      army=army.reject { |u| defenders[u[0]] }
      if @stronghold
        # Troops already at sea or in the air still have to be landed.
        ferry(turn.boats.select { |u| field_unit?(u) },turn.units,[],turn.home,turn.island,turn.tick,false)
        @operations.clear
        return storm_stronghold(turn,army)
      end
      army=lay_sieges(turn,army) if @strategy>=13 && !(@strategy>=15 && advanced_opening?(turn.tick))
      army=opening_expedition(turn,army)
      # Defend settlements as usual, but keep the summoning force off
      # expeditions when flyers are blocking access to supplies.
      if turn.air_blockade && (turn.spell_route || turn.kinds[:tower])
        army=army.reject { |u| u[1]==:mage }
      end
      army=send_claim_party(army,turn.tick) unless @objectives.empty?
      boats=turn.boats.select { |u| field_unit?(u) }
      ferry_ids=ferry(boats,turn.units,army,turn.home,turn.island,turn.tick,turn.exhausted)
      carriers=turn.units.select { |u| u[1]==:air_transport && field_unit?(u) && !@detector_ids&.key?(u[0]) && !shuttle_carrier?(u) }
      ferry_ids.merge!(airlift(carriers,turn.units,army,turn.home,turn.island,turn.tick)) unless carriers.empty?
      army=army.reject { |u| ferry_ids[u[0]] }
      groups=army.group_by do |u|
        medium=World::TROOPS[u[1]].last
        [medium,@chart.travelled(medium,u[2]).keys.min]
      end
      groups.each { |key,units| operate_force(turn,key,units,settlements) }
      @operations.select! { |key,_| groups.key?(key) }
    end

    def operate_force(turn,key,units,settlements)
      return if units.empty?
      medium=key.first
      op=@operations[key]
      origin=units.min_by { |u| [distance(u[2],turn.home),u[0]] }[2]
      reach=@chart.travelled(medium,origin)
      goal=expedition_goal(op,medium,units,origin,reach)
      return explore_with_army(turn,medium,units,reach,origin) unless goal
      # Temporary summons expire before a conventional reinforcement
      # wave can arrive. Attack together while their casters regenerate.
      if medium==:air && @summoned_flight && units.all? { |u| @summoned_flight[u[0]] }
        unless op && op[:goal]==goal && op[:summoned]
          op=@operations[key]={goal:goal,state: :attack,summoned:true}
        end
        op[:ids]=units.map(&:first)
        return advance_operation(turn,medium,units,goal,operation:op)
      end
      op=ground_operation(key,medium,goal,op)
      op[:ids]=units.map(&:first)
      power=force_power(units,goal)
      threat=hostile_power(goal,medium)
      home=settlements.select { |s| reach.key?(s) && !@enemy.key?(s) }.min_by { |s| [distance(s,turn.home),reach[s],s] }
      home||=reach.keys.reject { |s| @enemy.key?(s) }.min_by { |s| [distance(s,turn.home),s] }
      home||=origin
      contact=units.map { |u| u[2] }.uniq.sum { |s| hostile_power(s,medium) }
      abort_lost_assault(op,turn,medium,goal,units,power,contact)
      if %i[retreat waiting].include?(op[:state])
        # A timeout never clears a failed assault. Only reinforcements or
        # a freshly observed reduction of the defence can reopen it.
        improved=power>op[:failed_power]*1.3 || retreat_threat_reduced?(op,medium)
        safe=units.all? { |u| u[2]==home }
        if safe && improved
          op[:state]=:gather
          @failed_assaults&.delete([medium,goal])
        else
          cover=retreat_cover(units,home,safe,contact)
          retreat_to(units-cover,home)
          op[:state]=:waiting if safe
          return
        end
      end
      margin={easy:1.0,normal:1.2,hard:1.4}.fetch(@level)
      if op[:state]==:gather
        minimum=units.all? { |u| World::WORKERS.include?(u[1]) } ? kind_power(units.first[1]) : kind_power(:infantry)*2
        # Reinforcements will never come. An even fight is the best chance.
        margin,minimum=[margin,1.0].min,0 if @strategy>=15 && turn.exhausted
        if power<[threat*margin,minimum].max
          retreat_to(units,home)
          return
        end
        if units.any? { |u| u[2]!=origin }
          retreat_to(units,origin)
          return
        end
        op[:state]=:attack; op[:peak]=power
        op[:stages]=flanking_stages(medium,origin,goal,reach,units) if @level==:hard
      end
      op[:peak]=[op[:peak],power].max
      if op[:stages]
        if @strategy>=4 && op[:stages].keys.any? { |s| !reach.key?(s) || @enemy.key?(s) }
          op[:stages]=nil
        end
      end
      if op[:stages]
        arrived=op[:stages].all? { |s,ids| units.select { |u| ids.include?(u[0]) }.all? { |u| u[2]==s } }
        unless arrived
          op[:stages].each { |s,ids| march(units.select { |u| ids.include?(u[0]) },s,turn.tick) }
          return
        end
        op[:stages]=nil
      end
      advance_operation(turn,medium,units,goal,operation:op)
    end

    # On hard, healthy fighters hold the line while the wounded fall back.
    # Returns the units ordered to hold; the rest retreat.
    def retreat_cover(units,home,safe,contact)
      cover=[]
      if @level==:hard && !safe && contact.positive? && units.size>=4
        wounded=units.select { |u| u[3]<@seat.tree.property(u[1],'hp_max',1).to_f*0.6 && u[2]!=home }
        if wounded.any?
          cover=units.select { |u| u[3]>=@seat.tree.property(u[1],'hp_max',1).to_f*0.8 && World::TROOPS[u[1]][2]>=2 && @enemy.key?(u[2]) }.first([units.size/4,3].min)
          cover.each { |u| @seat.order(:hold,[u[0]]) unless u[5]&.first==:hold }
        end
      end
      cover
    end

    # A catapult outranges every tower. Siege the nearest enemy building it
    # can drive to: armed buildings first, then those that keep the player
    # alive. The referee picks a firing position; when the target is out
    # of sight, drive beside it first. Returns the army without catapults
    # that received such a task.
    def lay_sieges(turn,army)
      busy={}
      army.select { |u| u[1]==:catapult && field_unit?(u) }.each do |u|
        if u[5]&.first==:siege
          busy[u[0]]=true
          next
        end
        reach=@chart.travelled(:land,u[2])
        sites=@enemy.select { |s,e| e[1] && reach.key?(s) }.keys
        next if sites.empty?
        seen=sites.select { |s| turn.visible.include?(s) }
        target=seen.flat_map { |s| @seat.objects(s).filter_map { |r| [s,r] if r[0]==0 && World::BUILDINGS.key?(r[3]) && !@seat.allied?(r[2]) } }.
          min_by { |s,r| [kind_power(r[3]).positive? ? 0 : (@seat.tree.property(r[3],'provides_survival','1')!='0' ? 1 : 2),reach[s],r[1]] }
        if target
          s,r=target
          busy[u[0]]=true if @seat.order(:siege,[u[0]],[s,r[3],r[1]])==:ok
        else
          goal=sites.min_by { |s| [reach[s],s] }
          near=@chart.adjacent(goal).select { |s| reach.key?(s) && !@enemy.key?(s) }.min_by { |s| [reach[s],s] } || goal
          busy[u[0]]=true if u[5]==[:move,near] || @seat.order(:move,[u[0]],near)==:ok
        end
      end
      army.reject { |u| busy[u[0]] }
    end

    def ground_operation(key,medium,goal,op)
      return op if op && op[:goal]==goal && !op[:summoned]
      op=@operations[key]={goal:goal,ids:[],state: :gather,peak:0.0}
      # Operations are keyed by region, which changes when gates open or
      # new sectors are charted. A failed assault on the same goal stays
      # failed until reinforcements or a weaker defence reopen it.
      failure=@failed_assaults&.[]([medium,goal])
      op.merge!(failure,state: :waiting) if failure
      op
    end

    # Losses alone are no reason to abandon an assault that still has the
    # upper hand. Retreat when outmatched, or when worn down below the
    # strength now in contact.
    def abort_lost_assault(op,turn,medium,goal,units,power,contact)
      threshold={easy:0.45,normal:0.70,hard:0.85}.fetch(@level)
      return unless op[:state]==:attack && contact.positive? &&
        (power<contact*threshold || power<op[:peak]*threshold && power<contact)
      op.merge!(state: :retreat,failed_power:power,failed_threat:contact,
        failed_at:turn.tick,failed_sectors:units.map { |u| u[2] }.uniq.select { |s| hostile_power(s,medium).positive? },stages:nil)
      (@failed_assaults||={})[[medium,goal]]=op.slice(:failed_power,:failed_threat,:failed_at,:failed_sectors)
    end

    def retreat_threat_reduced?(op,medium)
      sectors=op[:failed_sectors]
      sectors && sectors.all? { |s| @chart.seen.fetch(s,-1)>op[:failed_at] } &&
        sectors.sum { |s| hostile_power(s,medium) }<op[:failed_threat]*0.7
    end

    # A neutral guard far stronger than this force is no expedition goal.
    # Waiting for it would keep a winning army home instead of hunting the
    # remains of a living opponent elsewhere on the map.
    def pursuable?(s,units,medium)
      entry=@enemy[s]
      return true if @strategy<13 || !entry || entry[6]!=false
      hostile_power(s,medium)<=force_power(units,s)*2
    end

    def expedition_goal(op,medium,units,origin,reach)
      goal=op && op[:state]!=:gather && @enemy.key?(op[:goal]) && (@strategy<4 || reach.key?(op[:goal])) && pursuable?(op[:goal],units,medium) ? op[:goal] :
        @enemy.keys.select { |s| reach.key?(s) && pursuable?(s,units,medium) }.min_by { |s| [hostile_power(s,medium)/[force_power(units,s),1.0].max+reach[s]*0.05+(@enemy[s][1] ? 0 : 0.2),s] }
      if !goal && medium==:land
        # A visible closed exit is a front too. Evaluate its defenders
        # before ordering the siege; never feed lone archers into it.
        blocked=reach.keys.flat_map { |s| Array(@chart.blocked_exits[s]) }
        goal=blocked.select { |s| @enemy.key?(s) }.min_by { |s| [distance(origin,s),s] }
      end
      if !goal && medium==:water
        enemy=@enemy.keys.find { |s| @enemy[s][1] }
        goal=reach.keys.select { |s| @chart.wet[s] }.min_by { |s| [distance(s,enemy),reach[s],s] } if enemy
      end
      goal
    end

    def explore_with_army(turn,medium,units,reach,origin)
      return if units.size<2
      return if units.any? { |u| u[5]&.first==:advance && u[2]!=u[5][1] }
      front=@chart.frontier(reach,medium).reject { |s| s==origin || !safe_leg(medium,origin,s) }
      front=reach.keys.select { |s| s!=origin && @chart.age(s)<turn.tick-240 && safe_leg(medium,origin,s) } if front.empty?
      goal=front.min_by { |s| [@chart.age(s)<0 ? 0 : 1,@chart.age(s),reach[s],s] }
      march(units,goal,turn.tick) if goal
    end

    # Armed units and towers first. Once nothing armed is near, finish the
    # opponent: workers before they rebuild, then the buildings that keep
    # the player alive, the most damaged first, and other structures last.
    def victim_rank(r)
      kind=r[3]
      if @strategy<13
        return [World::WORKERS.include?(kind) ? 2 : (kind_power(kind).positive? ? 0 : 1),-kind_power(kind)]
      end
      return [0,-kind_power(kind)] if kind_power(kind).positive? && !World::WORKERS.include?(kind)
      return [1,0] if World::WORKERS.include?(kind)
      [@seat.tree.property(kind,'provides_survival','1')!='0' ? 2 : 3,r[8] || 100]
    end

    def advance_operation(turn,medium,units,goal,operation:nil)
      if @strategy>=8 && operation
        # A local engagement survives walking around an unconnected edge.
        # Re-evaluating only geometric neighbours on every planning pass
        # alternated focus/advance and made armies turn back indefinitely.
        target=operation[:contact]
        if target
          s,kind,id=target
          # A detour can temporarily put the contact out of sight. Keep
          # its last observed position until that sector is seen again;
          # never query the hidden target's current position.
          lost=turn.visible.include?(s) && @seat.objects(s).none? { |r| r[0]==0 && r[1]==id && r[3]==kind && !@seat.allied?(r[2]) }
          reachable=!lost && units.all? { |u| @chart.travelled(medium,u[2]).key?(s) }
          operation.delete(:contact) unless reachable
        end
        unless operation[:contact]
          nearby=turn.visible.select { |s| @enemy.key?(s) && !shunned_camp?(s) && units.any? { |u| distance(s,u[2])<=1 } }
          # Do not divert a short-lived strike into a stronger patrol
          # once its exposed objective is visible and within one move.
          if operation[:summoned] && nearby.include?(goal) && @enemy[goal][1] && hostile_power(goal,medium).zero?
            strength=force_power(units)
            nearby=[goal] if nearby.any? { |s| hostile_power(s,medium)>strength }
          end
          victim=nearby.flat_map { |s| @seat.objects(s).filter_map { |r| [s,r] if r[0]==0 && !@seat.allied?(r[2]) } }.
            select { |s,r| units.all? { |u| @chart.travelled(medium,u[2]).key?(s) } &&
              (World::TROOPS[r[3]]&.last!=:air || units.all? { |u| @seat.tree.list(u[1],'target_types').include?('air') }) }.
            reject { |s,r| World::WORKERS.include?(r[3]) && s!=goal && units.none? { |u| u[2]==s } }.
            min_by { |s,r| [*victim_rank(r),units.map { |u| @chart.travelled(medium,u[2])[s] }.max,r[1]] }
          operation[:contact]=[victim[0],victim[1][3],victim[1][1]] if victim
        end
        if (target=operation[:contact])
          if turn.visible.include?(target[0])
            units.reject { |u| u[5]==[:focus_fire,*target] }.each_slice(64) { |group| @seat.order(:focus_fire,group.map(&:first),target) }
          else
            march(units,target[0],turn.tick)
          end
          return
        end
      end
      units.group_by { |u| u[2] }.each do |at,group|
        route=@chart.travelled(medium,at)
        # A shot from across a sector edge can keep an ordinary advance
        # engaged outside melee range. Focus the observed blocker so the
        # normal attack-destination resolver carries the group across.
        nearby=turn.visible.select { |s| distance(s,at)<=1 && @enemy.key?(s) && !shunned_camp?(s) }
        victim=nearby.flat_map { |s| @seat.objects(s).select { |r| r[0]==0 && !@seat.allied?(r[2]) }.map { |r| [s,r] } }.
          select { |s,r| route.key?(s) && (World::TROOPS[r[3]]&.last!=:air || group.all? { |u| @seat.tree.list(u[1],'target_types').include?('air') }) }.
          reject { |s,r| @strategy>=4 && World::WORKERS.include?(r[3]) && s!=at && s!=goal }.
          min_by { |s,r| [World::WORKERS.include?(r[3]) ? 2 : (kind_power(r[3]).positive? ? 0 : 1),-kind_power(r[3]),distance(at,s),r[1]] }
        if victim
          s,row=victim; target=[s,row[3],row[1]]
          changed=group.reject { |u| u[5]==[:focus_fire,*target] }
          changed.each_slice(64) { |batch| @seat.order(:focus_fire,batch.map(&:first),target) }
          next
        end
        if medium==:land && !route.key?(goal)
          attacked=attack_known_barrier(group,route,turn)
          if @strategy>=4 && !attacked
            # A remembered gate cannot be targeted through fog. Approach its
            # reachable end first, then acquire the actual visible obstacle.
            approach=route.keys.select { |s| Array(@chart.blocked_exits[s]).include?(goal) }.
              min_by { |s| [route[s],s] }
            march(group,approach,turn.tick) if approach
          end
        else
          march(group,goal,turn.tick)
        end
      end
    end

    def flanking_stages(medium,origin,goal,reach,units)
      return unless medium==:land && units.size>=6 && distance(origin,goal)>1
      sides=Array(@chart.exits[goal]).select { |s| s!=goal && reach.key?(s) && !@enemy.key?(s) }
      pair=sides.combination(2).select { |a,b| distance(a,b)>=2 }.
        min_by { |a,b| [reach[a]+reach[b],a,b] }
      return unless pair
      # Both approaches must be reachable without passing through the target.
      safe=@chart.travelled_avoiding(medium,origin,[goal])
      return unless pair.all? { |s| safe.key?(s) }
      groups=[[],[]]
      units.sort_by { |u| [-kind_power(u[1]),u[0]] }.each_with_index { |u,i| groups[i%2]<<u[0] }
      pair.zip(groups).to_h
    end
  end
end
