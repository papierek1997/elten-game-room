# frozen_string_literal: true

module GameRoomPowerEmpires
  # Orders use stable object identifiers. A remembered contact is never a
  # live target. All economic credit belongs to the worker, not the depot.
  module FieldMechanics
    def computer_control(seat)
      @computer[seat]=true if valid_seat?(seat)
    end

    def repairable?(u)
      u && !u.unfinished && !u.aboard && (World::BUILDINGS.key?(u.kind) || @tree.property(u.kind,'is_repairable','0')=='1')
    end
    def wounded?(u)
      repairable?(u) && u.hp<maximum_health(u)
    end
    def maximum_health(u)
      return DragonGrowth::STAGES.fetch(u.dragon_stage).health if u.kind==:dragon
      FleetRules.maximum_health(u.kind,@equipment[u.id])+mounted_health(u)
    end
    def published_objects(seat,s,omniscient:false,include_own:false)
      return [] unless omniscient || visible?(seat,s)
      rows=@sites[s].each_value.filter_map do |u|
        next if !include_own && u.seat==seat || !omniscient && !perceived?(seat,u)
        row=[0,u.id,u.seat,u.kind,u.plot,wounded?(u) ? 1 : 0,u.unfinished ? 1 : 0,u.unit_number]
        row << (u.hp*10/maximum_health(u)).floor.clamp(0,9)*10 if World::BUILDINGS.key?(u.kind) && wounded?(u)
        row[9]=true if abandoned?(u)
        row[10]=true if u.wings_folded
        row[11]=u.dragon_stage if u.kind==:dragon && u.dragon_stage.positive?
        row
      end
      if @resource_nodes
        visible_nodes(seat,s,omniscient).each { |mat,q,point| rows<<[1,point,mat,q] }
      end
      visible_plots(seat,s,omniscient).each { |point| rows<<[2,point] }
      rows
    end
    def automation_flags(seat,id)
      u=@owned[seat][id]
      return unless u
      flags=[u.auto_gather!=false,u.auto_repair!=false,u.stance || (World::WORKERS.include?(u.kind) ? :defensive : :offensive),!!@repeat_search&.[](id)]
      flags.push(!!u.wings_folded,u.dragon_stage,!!u.growth_waiting) if u.kind==:dragon
      state=tower_status(u)
      flags<<state if state
      flags
    end
    def legacy_gathering_rules!
      raise ArgumentError, 'gathering rules already in use' unless @tick.zero?
      @legacy_gathering_rules=true
    end
    private
    def announce_depletion(seat,sector,material)
      seen=@depleted_announced[seat]
      return if seen.key?([sector,material]) || material.nil? && seen.keys.any? { |s,_| s==sector }
      seen[[sector,material]]=true
      notice(seat,:depleted,sector,material)
    end
    def site_health(hp,work,duration)
      max=(hp*1000).round
      start=max*5/100
      (start+(max-start)*work/duration)/1000.0
    end
    def maintenance(kind)
      @maintenance[kind] ||= begin
        definition=@tree.has?(kind) ? @tree : TechTree.rule_for(kind)
        time=[(definition.property(kind,'time_cost',0).to_f*1000).round,1].max
        charge=definition.list(kind,'cost')
        cost=3.times.map { |i| (charge[i].to_f*1000).round*30*300/(time*100) }.freeze
        hp=(definition.property(kind,'hp_max').to_f*1000).round
        [cost,(hp*70*300/(time*100))/1000.0].freeze
      end
    end
    def nearby_workers_job(unit)
      return if abandoned?(unit)
      return if unit.aboard || @computer[unit.seat] || unit.seat>=@public_seats || @order_queues.key?(unit.id)
      # The first wave is waiting for its shuttle, even if it has no
      # gathering order yet. Do not send it off to a local deposit.
      return if !@legacy_landings && @shuttle_of&.key?(unit.id)
      return unless !unit.order || unit.order.first==:gather && !@imperative_orders.key?(unit.id) ||
        !@legacy_worker_rules && @automatic_repairs[unit.id]&.[](1)==:nearby
      return if unit.auto_gather==false && unit.auto_repair==false
      s=unit.sector
      jobs=(@idle_jobs||={})[[@teams[unit.seat],s]] ||= begin
        here=@sites[s].values.select { |u| allied?(u.seat,unit.seat) }
        stores=here.reject(&:unfinished).flat_map { |u| @tree.list(u.kind,'storable_resource_types') }.uniq
        [here.select { |u| wounded?(u) },stores.filter_map { |n| i=n.to_i; i if @stock[s]&.[](i).to_i.positive? }]
      end
      if !@legacy_worker_rules && nearby_repair(unit,jobs[0])
        return
      elsif @legacy_worker_rules && unit.auto_repair!=false && (u=jobs[0].find { |v| wounded?(v) && v!=unit && @economies[unit.seat].affords_parts?(maintenance(v.kind).first) })
        set_order(unit,[:repair,u.id])
      elsif !unit.order && unit.auto_gather!=false && !jobs[1].empty?
        i=jobs[1][(unit.id+s)%jobs[1].length]
        set_order(unit,[:gather,s,i])
      end
    end
    def store_for(u,material)
      ally=@teams[u.seat]
      key=[ally,u.sector,material,(@legacy_gathering_rules ? nil : u.plot)]
      @storage_paths ||= {}
      return @storage_paths[key] if @storage_paths.key?(key)
      @storage_paths[key]=if @legacy_gathering_rules
        @friends[ally].flat_map { |n| @depots[n].values }.select { |v|
          @tree.list(v.kind,'storable_resource_types').include?(material.to_s) && map.next_step(u.sector,v.sector,:land,ally)
        }.min_by { |v| [map.distance(u.sector,v.sector),v.id] }
      else
        delivery_routes(ally,u.sector,material).min_by { |v,entry,tail| [haul_distance(u.plot,entry)+tail,v.id] }&.first
      end
    end

    # Resource points are stable map identifiers; array indices change when
    # another deposit runs out. An explicit point always overrides automation.
    def resource_node_for(unit,sector,material,point)
      nodes=@resource_nodes[sector]
      return nodes.find { |m,q,p| m==material && q.positive? && (!point || p==point) } if point || @legacy_gathering_rules
      if unit.work_node && unit.work_node.first(2)==[sector,material]
        working=nodes.find { |m,q,p| m==material && q.positive? && p==unit.work_node[2] }
        return working if working
      end
      key=[@teams[unit.seat],sector,material]
      @gathering_nodes||={}
      cached=@gathering_nodes[key]
      return cached if cached && cached[1].positive?
      routes=delivery_routes(*key)
      @gathering_nodes[key]=nodes.select { |m,q,_| m==material && q.positive? }.min_by do |_,_,p|
        distance=routes.map { |_,entry,tail| haul_distance(p,entry)+tail }.min
        [distance || 0,p]
      end
    end

    # Share depot routes across workers and deposits for this simulation step.
    # Follow the same land flow as movement, including detours and wraparound
    # exits. Local legs use the middle of the passage, independent of lane ID.
    def delivery_routes(team,sector,material)
      @delivery_routes||={}
      @delivery_routes[[team,sector,material]] ||= @friends[team].flat_map { |n| @depots[n].values }.filter_map do |v|
        next unless @tree.list(v.kind,'storable_resource_types').include?(material.to_s)
        flow=map.flow(v.sector,:land,team)
        next unless flow && flow[sector]
        if sector==v.sector
          [v,v.plot,0]
        else
          s=sector; tail=0; arrival=nil; first=nil
          until s==v.sector
            to=flow[s]
            dx,dy=unit_crossing(s,to)
            exit=Terrain.point(dx*50,dy*50)
            first ||= exit
            tail+=haul_distance(arrival,exit) if arrival
            arrival=Terrain.point(-dx*50,-dy*50)
            s=to
          end
          [v,first,tail+haul_distance(arrival,v.plot)]
        end
      end
    end

    def haul_distance(a,b)
      ax,ay=a.divmod(101); bx,by=b.divmod(101)
      Integer.sqrt(((ax-bx)**2+(ay-by)**2)*1_000_000)
    end

    def clear_resource_routes
      @storage_paths&.clear
      @delivery_routes&.clear
      @gathering_nodes&.clear
    end
    def resource_target?(seat,arg)
      return false unless arg.is_a?(Array) && arg.size.between?(2,3)
      s,i,point=arg
      map.sector?(s) && visible?(seat,s) && i.is_a?(Integer) && i.between?(0,@materials-1) &&
        visible_stock(seat,s)[i].positive? && (point.nil? || @resource_nodes && visible_nodes(seat,s).any? { |m,q,p| m==i && q.positive? && p==point })
    end

    DefaultTarget = Struct.new(:square, :flags, :point, :entity, :resource, :passage, :shore)
    private_constant :DefaultTarget

    # Backspace designates one target, not one action for every selected
    # type. Resolve it once on the referee, then let each original unit
    # interpret it (worker gathers, barracks rallies, footman moves).
    def default_at(seat,ids,descriptor)
      return default_orders(seat,ids,descriptor) if @legacy_order_rules || !ids.is_a?(Array)
      release_retasked_crew(:contextual,ids.map { |id| @owned[seat][id] }) { default_orders(seat,ids,descriptor) }
    end

    def default_orders(seat,ids,descriptor)
      return :finished if @outcome || @withdrawn[seat]
      return :selection unless ids.is_a?(Array) && ids.size.between?(1,256) && ids.uniq.size==ids.size
      units=ids.map { |id| @owned[seat][id] }
      return :selection unless units.all? { |u| u && !u.aboard && !u.unfinished }
      target=resolve_default_target(seat,descriptor)
      return target if target.is_a?(Symbol)

      accepted=false
      failure=:unavailable
      units.each do |unit|
        action,arg=default_action_for(seat,unit,target)
        next unless action
        result=issue_default_order(seat,unit,action,arg,target.flags)
        if result==:ok
          accepted=true
        else
          failure=result
        end
      end
      accepted ? :ok : failure
    end

    def resolve_default_target(seat,descriptor)
      return :invalid unless descriptor.is_a?(Array) && descriptor.size.between?(3,5) && descriptor.all? { |n| n.is_a?(Integer) }
      square,flags,tag,*args=descriptor
      return :invalid unless map.sector?(square) && flags.between?(0,3)
      # Shore orders validate both known squares below, even in fog.
      return :no_target unless tag==0 || tag==1 || tag==6 && !@legacy_submarines || visible?(seat,square)
      target=DefaultTarget.new(square,flags)
      case tag
      when 0
        return :invalid unless args.empty?
      when 1
        return :invalid unless args.one? && args[0].between?(0,10200)
        target.point=args[0]
      when 2
        entity=@sites[square][args[0]]
        return :no_target unless args.one? && entity && perceived?(seat,entity)
        target.entity=entity
        target.point=entity.plot
      when 3
        resource=[square,*args]
        return :no_target unless resource_target?(seat,resource)
        target.resource=resource
        target.point=args[1] || terrain_marks(seat,square)[args[0]]
      when 4
        return :no_target unless args.one? && map.sector?(args[0]) && map.crossing(square,args[0]) && map.passable?(square,args[0],@teams[seat])
        target.passage=[square,args[0]]
      when 5
        return :no_target unless args.one? && @free_plots[square].include?(args[0])
        target.point=args[0]
      when 6
        return :no_target unless args.one? && shores(seat,square).include?(args[0])
        target.shore=[square,args[0]]
      else return :invalid
      end
      target
    end

    def default_action_for(seat,unit,target)
      square=target.square
      if target.shore
        destination=shore_destination(unit,target.shore)
        return World::TROOPS.key?(unit.kind) ? [:position,destination] : [:rally,destination.first]
      end
      return [:block,target.passage] if target.passage
      if target.entity
        action=default_entity_action(seat,unit,target)
        return action if action
      end
      return [:work,target.resource] if target.resource && World::WORKERS.include?(unit.kind)
      if Training::BUILDINGS.key?(unit.kind) && @economies[seat].status(unit.id)
        [:rally,target.resource || square]
      elsif unit.kind==:gunship && unit.stance==:offensive && !target.point
        [:advance,square]
      elsif World::TROOPS.key?(unit.kind)
        target.point ? [:position,[square,target.point]] : [:move,square]
      end
    end

    def default_entity_action(seat,unit,target)
      entity=target.entity
      unless allied?(seat,entity.seat)
        return unless target.flags>=2 && @weapons.key?(unit.kind) && World::TROOPS.key?(unit.kind)
        return [:focus_fire,[target.square,entity.kind,entity.id]]
      end
      worker=World::WORKERS.include?(unit.kind)
      return [:resume_build,entity.id] if worker && entity.unfinished
      if entity.seat==seat
        return [:load,entity.id] if default_passenger_fits?(unit,entity)
        return [:embark,entity.id] if !entity.unfinished && default_passenger_fits?(entity,unit)
      end
      [:repair,entity.id] if worker && wounded?(entity)
    end

    def default_passenger_fits?(carrier,passenger)
      capacity_of(carrier) && World::TROOPS[passenger.kind]&.last==:land &&
        MagicRules.accepts?(carrier.kind,passenger.kind) &&
        room_in(carrier)>=MagicRules.passenger_volume(carrier.kind,passenger.kind)
    end

    def issue_default_order(seat,unit,action,arg,flags)
      id=unit.id
      result=flags.zero? ? apply_order(seat,action,[id],arg) : dispatch_modified(seat,[id],[action,arg,flags])
      return result unless result==:ok
      remember_confirmed_order(seat,action,arg,[id])
      return :ok unless flags.zero?

      clear_order_queue(id)
      if FleetRules::TRANSPORTS.include?(unit.kind) && %i[move position].include?(action)
        set_priority(unit,true)
        unit.engaged_until=@tick
      else
        @imperative_orders.delete(id)
      end
      :ok
    end

    def start_rally(u,arg)
      if arg.is_a?(Array)
        s,material,point=arg
        if World::WORKERS.include?(u.kind) && resource_target?(u.seat,arg)
          set_order(u,[:gather,s,material,point].compact)
          return
        end
      else
        s=arg
      end
      set_order(u,[:move,s]) if u.sector!=s && map.next_step(u.sector,s,u.medium,@teams[u.seat])
    end
    def cancel_job(seat,u)
      bank=@economies[seat]
      if u.unfinished
        g,w=@unpaid_sites&.key?(u.id) ? [0,0] : World::BUILDINGS.fetch(u.kind)
        kill(u,cancelled:true)
      elsif (job=@upgrades.delete(u.id) || @paused_upgrades.delete(u.id))
        @resume_upgrades.delete(u.id)
        end_progress(u.id,:upgrade)
        g,w=TechTree.upgrade_cost(u.kind,job.first)
        bank.hold_upgrade(u.id,false)
      else
        return bank.cancel(u.id,research:true) ? :ok : :unavailable
      end
      bank.deposit(g,w)
      :ok
    end
    def share_tech(seat,tech)
      @friends.fetch(@teams[seat]).each do |n|
        next if @known[n][tech]
        @known[n][tech]=true
        @economies[n].prerequisites_changed
      end
    end
    def remember_sector(team,s)
      @passage_memory[team][s]=map.exits(s).map { |dest| [dest,map.crossing(s,dest),map.passable?(s,dest,team)] }
      owner=@friends[team].first
      contacts=Hash.new(0)
      @sites[s].each_value do |u|
        next if @teams[u.seat]==team || !perceived?(owner,u)
        contacts[[u.seat,u.kind]]+=1
      end
      contacts.empty? ? @intelligence[team].delete(s) : @intelligence[team][s]=[@tick,contacts]
    end
    def last_contacts(team,s)
      snap=@intelligence[team][s]
      return {} unless snap
      at,contacts=snap
      return contacts.dup if @tick-at<=720
      contacts.select { |(_,kind),_| World::BUILDINGS.key?(kind) }
    end
    def stationary_guard(u,edge=nil)
      old=@guarding.delete(u.id)
      if old
        @guards[old].delete(u.id)
        @guards.delete(old) if @guards[old].empty?
        map.guard(old[0],old[1],@guards[old]&.values&.uniq)
      end
      if edge
        @guarding[u.id]=edge
        (@guards[edge]||={})[u.id]=@teams[u.seat]
        map.guard(edge[0],edge[1],@guards[edge].values.uniq)
      end
    end
  end
end
