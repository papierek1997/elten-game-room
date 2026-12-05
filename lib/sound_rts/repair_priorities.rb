# frozen_string_literal: true

module GameRoomRTS
  module RepairPriorities
    private

    def release_automatic_repair(id)
      job=@automatic_repairs.delete(id)
      return unless job
      crew=@repair_crews[job[0]]
      crew&.delete(id)
      @repair_crews.delete(job[0]) if crew&.empty?
    end

    def remember_automatic_repair(unit,site,scope)
      old=@automatic_repairs[unit.id]
      release_automatic_repair(unit.id) if old && old[0]!=site.id
      @automatic_repairs[unit.id]=[site.id,scope,@tick+4]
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
      was_automatic=@automatic_repairs[unit.id]&.[](1)==:nearby
      site=automatic_repair_target(unit,sites,:nearby) if unit.auto_repair!=false
      if site
        if unit.order!=[:repair,site.id]
          set_order(unit,[:repair,site.id])
          remember_automatic_repair(unit,site,:nearby)
        end
        true
      else
        set_order(unit,nil) if was_automatic
        false
      end
    end
  end
end
