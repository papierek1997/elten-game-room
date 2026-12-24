# frozen_string_literal: true
module GameRoomPowerEmpires
  module FortificationMenu
    using GameRoomLocalization::Translations
    KINDS=%i[earthwork wall massive_wall gate massive_gate watchpost guard cannon_tower rune_circle].freeze
    private
    def fortification_controls
      controls=Controls.new(@seat)
      controls.goto(@view.sector)
      controls.directory_select(fortification_rows.select { |r| @all_fortifications || r[2]==@view.sector }.map(&:first))
      controls
    end

    def browse_fortification_orders(key)
      controls=fortification_controls
      options=if @all_fortifications
        controls.garrison_actions
      else
        controls.actions.select do |op,arg,_|
          %i[load_all unload].include?(op) || op==:upgrade && %i[guard cannon_tower wall massive_wall massive_gate].include?(arg)
        end
      end
      if key==:validate
        return choose_fortification unless @chosen_order
        choice=options.find { |c| picked_order?(c,@chosen_order) }
        @chosen_order=nil
        return @say.call(_('That order is no longer available.')) unless choice
        return unless confirm_wall_upgrade(choice)
        result=controls.execute(choice)
        speak_order_result(result,0,nil,controls.confirmed_orders) unless result==:queued
        refresh_cell
        return
      end
      unless %i[next_order prev_order].include?(key)
        return @say.call(_('Choose an order with A first.'))
      end
      if options.empty?
        @chosen_order=nil
        return @say.call(_('No orders of this kind are available here.'))
      end
      cursor=options.index { |c| picked_order?(c,@chosen_order) }
      step=key==:next_order ? 1 : -1
      choice=options[cursor ? (cursor+step)%options.size : (step<0 ? -1 : 0)]
      @chosen_order=order_signature(choice)
      name=order_label(choice)
      @say.call(@all_fortifications ? name : [coordinate,name].join(', '))
    end

    def fortification_rows
      @view.available.select { |r| !r[4] && KINDS.include?(r[1]) }.
        sort_by { |r| [KINDS.index(r[1]),@view.number(r)] }
    end
    def fortification_summary
      rows=fortification_rows
      update_garrison_counts
      posts=_('Posts: %{count} of %{capacity}') % {
        count:rows.sum { |r| @garrison_counts[r[0]] },
        capacity:rows.sum { |r| World::TRANSPORT.fetch(r[1],0) }}
      text=[_('Fortifications'),posts].join(', ')
      eliminated? ? _('Observing %{player}: %{units}.') % {player:observing_name,units:text} : text
    end
    def cycle_buildings(step)
      rows=@view.building_rows
      entries=[]
      rows.each do |r|
        if KINDS.include?(r[1])
          entries<<:fortifications unless entries.include?(:fortifications)
        else
          entries<<r[0]
        end
      end
      if entries.empty?
        clear_failed_selection
        return @say.call(_('No matching units.'))
      end
      selected=@view.selection.first
      in_group=@fortifications_pending || selected && KINDS.include?(selected[1])
      cursor=in_group ? :fortifications : selected&.first
      old=entries.index(cursor)
      current=entries[old ? (old+step)%entries.size : (step<0 ? -1 : 0)]
      if current==:fortifications
        clear_failed_selection
        @all_fortifications=false
        @fortifications_pending=true
        @say.call(fortification_summary)
      else
        finish_selection(@view.directory_select([current]))
      end
    end
    def choose_fortification
      if @seat.respond_to?(:roster_complete?) && !@seat.roster_complete?
        @pending_selection=:validate
        return
      end
      rows=fortification_rows
      if rows.empty?
        @fortifications_pending=false
        return @say.call(_('No matching units.'))
      end
      watchposts=rows.select { |r| r[1]==:watchpost && !r[5] }
      selected=choose_tabbed_catalog([rows,watchposts],
        [_('Fortifications. Tab: watchtowers awaiting an upgrade.'),_('Watchtowers awaiting an upgrade. Tab: all fortifications.')],
        _('No watchtowers awaiting an upgrade.')) { |r| unit_line(r) }
      return @say.call(fortification_summary) unless selected
      id=selected[0]
      if fortification_rows.any? { |r| r[0]==id }
        finish_selection(@view.directory_select([id]))
      else
        @say.call(_('That unit is no longer available.'))
      end
    end
  end
end
