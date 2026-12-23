# frozen_string_literal: true

module GameRoomPowerEmpires
  # Reserve a project's identity and materials, not a remote foundation.
  # Only assigned workers/queue entries retain it; no per-tick world scan.
  module Construction
    def legacy_worker_rules!
      raise ArgumentError, 'construction rules already in use' unless @tick.zero? && @construction_plans.empty?
      @legacy_worker_rules=true
    end

    private

    def begin_construction(seat,list,kind,square,point)
      if @legacy_worker_rules
        site=create(seat,kind,square,unfinished:true,exit_to:exit_structure?(kind) ? point : nil,
          plot:exit_structure?(kind) ? nil : point)
        list.each { |u| set_order(u,[:build,site.id]) }
        return
      end
      id=(@identity+=1)
      plan={id:id,seat:seat,kind:kind,sector:square,point:point,workers:list.to_h { |u| [u.id,true] }}
      @construction_plans[id]=plan
      list.each { |u| set_order(u,[:build,id]) }
      first=list.select { |u| u.sector==square }.min_by(&:id)
      place_construction(plan,first) if first
    end

    def approach_construction(unit,plan)
      unless unit.sector==plan[:sector]
        unless move(unit,plan[:sector])
          set_order(unit,nil)
          notice(unit.seat,:queue_failed,unit.sector,unit.kind)
          return
        end
      end
      # Creating a foundation changes @entities. Defer just that mutation
      # until the work iteration ends, preserving the first arrival's point.
      @arriving_builders[plan[:id]] ||= [unit,unit.plot] if unit.sector==plan[:sector]
    end

    def place_construction(plan,worker,origin=worker.plot)
      id,seat,kind,square,point=plan.values_at(:id,:seat,:kind,:sector,:point)
      return unless @construction_plans[id].equal?(plan) && worker.order==[:build,id]
      return if kind==:rune_circle && !rune_builder_present?(seat,square)
      on_exit=exit_structure?(kind)
      meadow=!on_exit && @tree.property(kind,'is_buildable_anywhere')!='1'
      if meadow && point.nil?
        x,y=origin.divmod(101)
        point=@free_plots[square].min_by do |p|
          px,py=p.divmod(101)
          [(px-x)**2+(py-y)**2,p]
        end
      elsif on_exit && point.nil?
        point=free_exits(square).first
      end
      available=on_exit ? free_exits(square).include?(point) : (!meadow || @free_plots[square].include?(point))
      unless available
        cancel_construction(plan)
        notice(seat,:queue_failed,square,kind)
        return
      end
      @construction_plans.delete(id)
      create(seat,kind,square,unfinished:true,exit_to:on_exit ? point : nil,plot:meadow ? point : nil,identity:id)
    end

    def place_arriving_construction
      @arriving_builders.each do |id,(worker,point)|
        plan=@construction_plans[id]
        place_construction(plan,worker,point) if plan
      end
    end

    def release_construction_worker(id,worker_id)
      plan=@construction_plans[id]
      return unless plan
      plan[:workers].delete(worker_id)
      cancel_construction(plan) if plan[:workers].empty?
    end

    def cancel_construction(plan)
      return unless @construction_plans.delete(plan[:id])
      @economies[plan[:seat]].deposit(*World::BUILDINGS.fetch(plan[:kind]).first(2))
      plan[:workers].each_key do |id|
        u=@entities[id]
        set_order(u,nil) if u && u.order==[:build,plan[:id]]
      end
    end

    def clear_order_queue(id)
      line=@order_queues.delete(id)
      Array(line).each do |_,_,_,foundation|
        next unless foundation && (project=foundation[:id])
        next if @entities[id]&.order==[:build,project]
        release_construction_worker(project,id)
      end
    end

    def retain_queued_builders(foundation,seat)
      plan=@construction_plans[foundation[:id]]
      return unless plan
      foundation[:workers].each do |id|
        next unless @owned[seat].key?(id) && @order_queues[id]&.any? { |row| row[3].equal?(foundation) }
        plan[:workers][id]=true
      end
    end
  end
end
