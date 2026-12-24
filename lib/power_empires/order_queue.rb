# frozen_string_literal: true

module GameRoomPowerEmpires
  # A queued decision belongs to the unit in the simulation, not its UI.
  # Only player commands enter the journal. Jobs revalidate on execution
  # and are reconstructed in exactly the same order by a new referee.
  module OrderQueue
    QUEUE_LIMIT=8
    MOBILE=%i[move advance position patrol work gather tend repair repair_all build resume_build cast embark load load_all unload unload_here deliver hold block focus_fire siege fold_wings spread_wings surface submerge].freeze
    BUILDING=%i[train train_once research upgrade rally load load_all unload].freeze
    MODIFIABLE=(MOBILE+BUILDING).freeze
    def self.foundation?(kind,arg)
      kind.to_s=='build' || kind.to_s=='modified' && arg.is_a?(Array) && arg[0].to_s=='build'
    end
    private
    def dispatch_modified(seat,ids,request)
      return :finished if @outcome || @withdrawn[seat]
      return :invalid unless request.is_a?(Array) && request.size==3
      action,target,flags=request
      return :invalid unless MODIFIABLE.include?(action) && [1,2,3].include?(flags)
      return :invalid if @legacy_order_rules && %i[surface submerge].include?(action)
      return :selection unless ids.is_a?(Array) && ids.size.between?(1,256) && ids.uniq.size==ids.size
      units=ids.map { |id| @owned[seat][id] }
      return :selection unless units.all? { |u| u && !u.unfinished && !u.aboard }
      # ProductionOrder in SoundRTS always buys a FIFO slot, with or without Shift.
      return apply_order(seat,action,ids,target) if action==:train_once || action==:research
      append=flags.odd?
      force=flags>=2
      if !append || units.none? { |u| busy_for_queue?(u) || @order_queues.key?(u.id) }
        result=apply_order(seat,action,ids,target)
        if result==:ok
          units.each do |u|
            clear_order_queue(u.id) unless append
            set_priority(u,force)
          end
        end
        return result
      end
      return :queue_full if units.any? { |u| @order_queues[u.id]&.size.to_i>=QUEUE_LIMIT }
      # Validate the request's shape at the wire boundary too. Only the
      # authoritative action spends resources or looks up a live target.
      return :selection if units.any? { |u| World::TROOPS.key?(u.kind) ? !MOBILE.include?(action) && action!=:upgrade : !BUILDING.include?(action) }
      # A group commissions one site even when workers finish earlier jobs on different ticks.
      foundation={workers:ids.dup} if action==:build
      units.each do |u|
        (@order_queues[u.id]||=[]) << [action,target,force,foundation]
        # A producer repeats indefinitely by design. A queued change takes
        # effect after the paid recruit; do not cancel or refund that recruit.
        bank=@economies[seat]
        bank.stop(u.id) if bank.status(u.id)&.[](:repeat)
      end
      :ok
    end

    def set_priority(u,force)
      # Priority applies to this order only, never to the next selection.
      if force && u.order then @imperative_orders[u.id]=u.order
      else @imperative_orders.delete(u.id) end
    end
    def busy_for_queue?(u)
      u.order || !@legacy_order_rules && @depth_changes.key?(u.id) || @upgrades.key?(u.id) || @labs[u.seat].key?(u.id) || @economies[u.seat].status(u.id)&.[](:training)
    end
    def advance_order_queues
      # An Enter order issued by a passenger can enqueue work for its
      # transport. Start that new queue on the next step, never mid-iteration.
      @order_queues.keys.each do |id|
        line=@order_queues[id]
        next unless line
        u=@entities[id]
        unless u && !u.aboard
          clear_order_queue(id)
          next
        end
        next if busy_for_queue?(u)
        kind,target,force,foundation=line.shift
        if foundation && foundation[:attempted]
          site=@entities[foundation[:id]]
          plan=@construction_plans[foundation[:id]]
          result=if plan && plan[:seat]==u.seat
            if map.next_step(u.sector,plan[:sector],:land,@teams[u.seat])
              set_order(u,[:build,plan[:id]])
              :ok
            else
              release_construction_worker(plan[:id],id)
              :route
            end
          elsif site && allied?(site.seat,u.seat)
            site.unfinished ? apply_order(u.seat,:resume_build,[id],site.id) : :ok
          else
            :site
          end
        else
          result=depth_reached?(u,kind) ? :ok : apply_order(u.seat,kind,[id],target)
          if foundation
            foundation[:attempted]=true
            foundation[:id]=u.order[1] if result==:ok
            retain_queued_builders(foundation,u.seat) if result==:ok
          end
        end
        if result==:ok
          set_priority(u,force)
          bank=@economies[u.seat]
          bank.stop(id) if !line.empty? && bank.status(id)&.[](:repeat)
        else
          notice(u.seat,:queue_failed,u.sector,u.kind)
        end
        @order_queues.delete(id) if line.empty? && @order_queues[id].equal?(line)
      end
    end
  end
end
