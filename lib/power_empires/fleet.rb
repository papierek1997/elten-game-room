# frozen_string_literal: true
require_relative 'fleet_rules'

module GameRoomPowerEmpires
  module Fleet
    def fleet_status(seat,id)
      u=@owned[seat]&.[](id)
      return unless u && FleetRules.equipment(u.kind).any?
      slots=@deck_slots[id] || []
      status={equipment:(@equipment[id] || {}).keys,mode:@deck_modes.fetch(id,:default),
        slots:slots.map { |v| v && [v[0],[v[1]-@tick,0].max] },
        refit:@refits[id]&.values_at(:tech,:remaining,:active),risk:((1-platform_accuracy(u))*100).round}
      if u.kind==:submarine && !@legacy_submarines
        status[:depth]=u.depth_state || :submerged
        queued=@order_queues[id]&.reverse_each&.find { |row| %i[surface submerge].include?(row[0]) }
        status[:next_depth]=queued[0] if queued
      end
      status
    end

    private
    def prepare_fleet(seed)
      @rescue_random=Random.new(seed ^ 0x535542)
      @depth_changes={}
      @equipment,@refits,@deck_slots,@deck_modes,@deck_casts,@mana_reservations={},{},{},{},{},{}
      @incoming_fire,@fires,@panic,@cast_retreat={},{},{},{}
    end

    def equip_new_unit(u)
      FleetRules.equipment(u.kind).each { |tech| equip_unit(u,tech) if @known[u.seat][tech] }
    end

    def equipped?(u,tech); !!@equipment.dig(u.id,tech); end
    def equip_unit(u,tech)
      return if equipped?(u,tech)
      old=maximum_health(u)
      (@equipment[u.id]||={})[tech]=true
      # Preserve damage rather than granting a free full repair.
      u.hp+=maximum_health(u)-old
      @roster_versions[u.seat]+=1
    end

    def hull_stats(u)
      FleetRules::HULL[u.kind] if equipped?(u,:hull) || equipped?(u,:air_hull)
    end

    def refit_order(u,tech)
      return :unavailable unless FleetRules.equipment(u.kind).include?(tech) && !equipped?(u,tech)
      return :prerequisite unless @known[u.seat][tech]
      return :busy if @refits.key?(u.id) || @deck_casts.key?(u.id)
      lab_kind=u.kind==:air_transport ? :workshop : :shipyard
      medium=World::TROOPS.fetch(u.kind).last
      choices=@owned[u.seat].each_value.flat_map do |lab|
        next [] unless lab.kind==lab_kind && !lab.unfinished && !@upgrades.key?(lab.id)
        berths=medium==:water ? map.adjacent(lab.sector).select { |s| map.occupiable?(s,:water) } : [lab.sector]
        berths.filter_map { |s| [map.distance(u.sector,s),lab.id,s] if map.next_step(u.sector,s,medium,@teams[u.seat]) }
      end
      choice=choices.min
      return :route unless choice
      g,w,ticks=FleetRules.retrofit_price(u.kind,tech)
      return :resources if @economies[u.seat].gold<g || @economies[u.seat].wood<w
      set_order(u,[:refit,tech])
      @refits[u.id]={tech:tech,lab:choice[1],berth:choice[2],cost:[g,w],total:ticks,remaining:ticks,paid:false,active:false}
      :ok
    end

    def cancel_refit(u,refund:true)
      job=@refits.delete(u.id)
      return false unless job
      if refund && job[:paid]
        @economies[u.seat].deposit(*job[:cost].map { |n| n*job[:remaining]/job[:total] })
      end
      end_progress(u.id,:refit)
      true
    end

    def advance_refits
      used=Hash.new(0)
      @refits.keys.each do |id|
        u=@entities[id]; job=@refits[id]; lab=@entities[job[:lab]]
        unless u && lab && lab.seat==u.seat && !lab.unfinished
          cancel_refit(u) if u
          set_order(u,nil) if u
          next
        end
        next if @panic.key?(id)
        if u.sector!=job[:berth]
          unless map.next_step(u.sector,job[:berth],World::TROOPS.fetch(u.kind).last,@teams[u.seat])
            set_order(u,nil)
            notice(u.seat,:queue_failed,u.sector,u.kind)
            next
          end
          move(u,job[:berth])
          next
        end
        slots=2-(@economies[u.seat].production_pending?(lab.id) ? 1 : 0)
        active=used[lab.id]<slots && !@upgrades.key?(lab.id) && !@panic.key?(id)
        unless active
          end_progress(id,:refit) if job[:active]
          job[:active]=false
          next
        end
        unless job[:paid]
          next unless @economies[u.seat].spend(*job[:cost])
          job[:paid]=true
        end
        used[lab.id]+=1
        resume_progress(id,:refit,job[:total],job[:remaining]) unless job[:active]
        job[:active]=true
        job[:remaining]-=1
        next if job[:remaining].positive?
        @refits.delete(id)
        equip_unit(u,job[:tech])
        set_order(u,nil)
        notice(u.seat,:retrofitted,u.sector,job[:tech])
      end
    end

    def fleet_action(seat,action,list,target)
      case action
      when :pause_research,:resume_research
        return :invalid unless target.nil? && list.one?
        @economies[seat].public_send(action,list.first.id) ? :ok : :unavailable
      when :refit
        list.one? ? refit_order(list.first,target) : :selection
      when :cancel_refit
        return :unavailable unless list.one? && @refits.key?(list.first.id)
        set_order(list.first,nil); :ok
      when :deck_mode then set_deck_mode(list,target)
      when :deck_assign then assign_deck_position(list,target)
      when :deck_cast then order_deck_cast(list,target)
      end
    end

    def forget_fleet_unit(u)
      cancel_refit(u,refund:false)
      cancel_deck_cast(u)
      @equipment.delete(u.id); @deck_modes.delete(u.id); @deck_slots.delete(u.id)
      @incoming_fire.delete(u.id); @fires.delete(u.id); @panic.delete(u.id); @cast_retreat.delete(u.id)
    end
  end
end
