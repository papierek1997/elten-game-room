# frozen_string_literal: true
module GameRoomPowerEmpires
  module WorldProgression
    private
    def observe_producer(p,i)
      p.on_job do |id,start,duration,job,active|
        lab=job.is_a?(Production::Research)
        if duration
          @labs[i][id]=[job.kind,start+duration] if lab
          if lab && duration<Development::TECH.fetch(job.kind)[3]
            resume_progress(id,:research,Development::TECH.fetch(job.kind)[3],duration)
          else
            start_progress(id,lab ? :research : :train,start,duration)
          end
        else
          @researching[i].delete(job.kind) if lab
          @labs[i].delete(id) if lab && active
          end_progress(id,lab ? :research : :train) if active
        end
      end
      p.on_pause { |id,_,paused| end_progress(id,:research) if paused }
    end

    def resign(seat,ids,target)
      return :unavailable unless @public_seats>1 && seat<@public_seats && !@owned[seat].empty?
      return :invalid unless ids==[] && target.nil?
      @withdrawn[seat]=true
      @pending_surrenders ||= []
      @pending_surrenders << seat
      @public_seats.times { |viewer| notice(viewer,:surrender,0,seat) }
      @withdrawal_pending=true
      @scripts&.retire(seat)
      @legacy_strategy_rules ? remove_side(seat) : abandon_side(seat)
      return :ok
    end

    def advance_completed_upgrades
      @upgrades.delete_if do |id,(kind,due)|
        next false if due>@tick
        u=@entities.fetch(id)
        previous_hp=u.hp<maximum_health(u) ? u.hp : nil
        release_number(u)
        # A passenger left the map and holds no sight of the boarding sector.
        sighted=@legacy_order_rules || !u.aboard
        visibility(u.seat,u.sector,-1,u.kind) if sighted
        unit_detector(u,-1) if sighted
        if World::BUILDINGS.key?(u.kind)
          bank=@economies[u.seat]
          rally=bank.status(id)&.fetch(:rally)
          decommission(u,keep_production:true)
          u.kind,u.hp=kind,previous_hp || World::BUILDINGS.fetch(kind)[3]+mounted_health(u)
          commission(u,keep_production:true)
          bank.rally(id,rally) if rally
          bank.hold_upgrade(id,false)
        else
          u.kind,u.hp=kind,previous_hp || World::TROOPS.fetch(kind)[0]
          @regeneration[kind].to_f.positive? ? @regenerating[u.id]=u : @regenerating.delete(u.id)
        end
        assign_number(u)
        visibility(u.seat,u.sector,1,u.kind) if sighted
        unit_detector(u,1) if sighted
        @roster_versions[u.seat]+=1
        notice(u.seat,:built,u.sector,kind,u.plot)
        true
      end
    end

    def advance_producers
      @economies.each_with_index do |bank, seat|
        bank.advance.each do |id, type, rally|
          producer = @owned[seat].fetch(id)
          if type.is_a?(Production::Research)
            tech=type.kind
            @researching[seat].delete(tech)
            @labs[seat].delete(id) if @labs[seat][id]&.first==tech
            share_tech(seat,tech)
            notice(seat,:researched,producer.sector,tech)
            next
          end
          medium = World::TROOPS.fetch(type)[5]
          spawn = producer.sector
          spawn = map.adjacent(spawn).find { |s| map.occupiable?(s, medium) } unless map.occupiable?(spawn, medium)
          point=free_landings(spawn,medium,origin:(spawn==producer.sector ? producer.plot : Terrain::CENTER),maximum:1).first if spawn
          unless spawn && point
            gold,wood,food,_,stone=bank.price_for(type)
            bank.release_unit(food)
            bank.deposit(gold,wood,stone || 0)
            notice(seat,:no_launch_space,producer.sector,type)
            next
          end
          unit = create(seat, type, spawn)
          unit.plot=point
          start_depth_change(unit,:diving) if type==:submarine && !@legacy_submarines
          @scores[seat][0]+=1
          start_rally(unit,rally)
          notice(seat, :trained, producer.sector, type)
        end
      end
    end
  end
end
