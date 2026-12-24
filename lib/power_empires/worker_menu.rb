# frozen_string_literal: true
module GameRoomPowerEmpires
  module WorkerMenu
    using GameRoomLocalization::Translations
    BEHAVIOR_ORDERS=%i[auto_gather auto_repair mode_offensive mode_defensive repeat_search].freeze
    WORKER_ORDER=%i[building_menu build work resume_build repair repair_all tend
      move position waypoint stop embark behavior_menu advance patrol focus_fire block hold].freeze
    private
    def worker_selection?
      rows=@view.selection
      !rows.empty? && rows.all? { |r| World::WORKERS.include?(r[1]) }
    end
    def grouped_worker_behavior(options)
      return options unless @view.selection.all? { |r| World::TROOPS.key?(r[1]) }
      settings=options.select { |c| BEHAVIOR_ORDERS.include?(c.first) }
      return options if settings.empty?
      options.reject { |c| BEHAVIOR_ORDERS.include?(c.first) }+
        [[:behavior_menu,nil,settings.flat_map(&:last).uniq]]
    end
    def worker_order_priority(choice)
      op,arg=choice
      op=arg.first if op==:unavailable_plan
      WORKER_ORDER.index(op) || WORKER_ORDER.size
    end
    def choose_worker_behavior
      options=order_options.select { |c| BEHAVIOR_ORDERS.include?(c.first) }
      return @say.call(_('That order is no longer available.')) if options.empty?
      options.sort_by! { |c| BEHAVIOR_ORDERS.index(c.first) }
      index=@choose.call(_('Behavior'),options.map { |c| order_label(c) })
      return @say.call(describe_selection) unless index.is_a?(Integer) && index.between?(0,options.size-1)
      current=order_options.find { |c| picked_order?(c,order_signature(options[index])) }
      return @say.call(_('That order is no longer available.')) unless current
      issue_order(current)
    end
  end
end
