# frozen_string_literal: true

module GameRoomPowerEmpires
  module RepairPriorities
    def legacy_repair_resumption!
      raise ArgumentError, 'repair rules already in use' unless @tick.zero?
      @legacy_repair_resumption=true
    end

    private

    def release_automatic_repair(id)
      job=@automatic_repairs.delete(id)
      return unless job
      crew=@repair_crews[job[0]]
      crew&.delete(id)
      @repair_crews.delete(job[0]) if crew&.empty?
    end

    def remember_automatic_repair(unit,site,scope,resume:nil)
      old=@automatic_repairs[unit.id]
      resume ||= old&.[](3)
      release_automatic_repair(unit.id) if old && old[0]!=site.id
      @automatic_repairs[unit.id]=[site.id,scope,@tick+4]
      @automatic_repairs[unit.id]<<resume if resume
      (@repair_crews[site.id]||={})[unit.id]=true
      site
    end

    def rescue_site?(site)
      return false unless World::BUILDINGS.key?(site.kind)
      maximum=maximum_health(site)
      if site.hp>=maximum*0.5
        @repair_rescues.delete(site.id)
      elsif site.hp<maximum*0.3
        @repair_rescues[site.id]=true
      end
      @repair_rescues.key?(site.id)
    end

    def repair_distance(unit,site)
      x,y=unit.plot.divmod(101); xx,yy=site.plot.divmod(101)
      xx+=(site.sector%map.width-unit.sector%map.width)*100
      yy+=(site.sector/map.width-unit.sector/map.width)*100
      (xx-x)**2+(yy-y)**2
    end

    # Keep an ordinary assignment until completion. Emergencies are reviewed
    # once per game second per worker, with shared candidates supplied by the
    # existing sector/owned-site caches. Hysteresis prevents threshold hopping.
    def automatic_repair_target(unit,sites,scope)
      old=@automatic_repairs[unit.id]
      current=@entities[old[0]] if old && old[1]==scope
      current=nil unless current && sites.include?(current) && wounded?(current) && allied?(unit.seat,current.seat)
      return current if current && @tick<old[2]
      available=sites.select do |v|
        v!=unit && wounded?(v) && allied?(unit.seat,v.seat) &&
          map.next_step(unit.sector,v.sector,:land,@teams[unit.seat]) &&
          (scope==:all || @economies[unit.seat].affords_parts?(maintenance(v.kind).first))
      end
      current=nil unless available.include?(current)
      urgent=available.select { |v| rescue_site?(v) }
      site=if urgent.empty?
        current || available.min_by { |v| [v.hp/maximum_health(v),repair_distance(unit,v),v.id] }
      else
        choice=urgent.min_by { |v| [v.hp<maximum_health(v)*0.3 ? 0 : 1,
          @repair_crews[v.id]&.size.to_i,v.hp/maximum_health(v),repair_distance(unit,v),v.id] }
        # Leave one worker on each rescued building. Extra workers may help
        # an uncovered emergency, but do not swap between occupied targets.
        newly_critical=current && current.hp>=maximum_health(current)*0.3 &&
          choice.hp<maximum_health(choice)*0.3 && @repair_crews[choice.id]&.empty?!=false
        if current && urgent.include?(current) && !newly_critical &&
            (@repair_crews[current.id]&.size.to_i<=1 || @repair_crews[choice.id]&.size.to_i>0)
          current
        else
          choice
        end
      end
      unless site
        release_automatic_repair(unit.id)
        return nil
      end
      remember_automatic_repair(unit,site,scope)
    end

    def nearby_repair(unit,sites)
      previous=@automatic_repairs[unit.id]
      was_automatic=previous&.[](1)==:nearby
      resume=previous&.[](3)
      resume ||= unit.order.dup if !@legacy_repair_resumption && unit.order&.first==:gather
      site=automatic_repair_target(unit,sites,:nearby) if unit.auto_repair!=false
      if site
        if unit.order!=[:repair,site.id]
          set_order(unit,[:repair,site.id])
          remember_automatic_repair(unit,site,:nearby,resume:resume)
        end
        true
      else
        resume_after_repair(unit,resume) if was_automatic
        false
      end
    end

    # Only nearby automation can suspend gathering. Manual replacement orders
    # release this record through set_order, so they cannot resurrect an old job.
    def finish_nearby_repair(unit)
      job=@automatic_repairs[unit.id]
      resume_after_repair(unit,job&.[](1)==:nearby ? job[3] : nil)
    end

    def resume_after_repair(unit,order)
      if order && !@legacy_repair_resumption
        _,sector,material,point=order
        material ||= @stock[sector]&.index(&:positive?)
        reachable=map.next_step(unit.sector,sector,:land,@teams[unit.seat])
        deposit=material && @stock[sector]&.[](material).to_i.positive? &&
          (!point || @resource_nodes[sector].any? { |m,q,p| m==material && q.positive? && (!@legacy_order_rules || p==point) })
        # A load already carried still needs delivery even if its deposit ran out.
        order=nil unless store_for(unit,unit.cargo ? unit.cargo[0] : material) &&
          (unit.cargo || reachable && deposit)
      else
        order=nil
      end
      set_order(unit,order)
    end
  end
end
