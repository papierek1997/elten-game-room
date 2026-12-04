# frozen_string_literal: true
module GameRoomRTS
  module FortificationMenu
    using GameRoomLocalization::Translations
    KINDS=%i[earthwork wall massive_wall gate massive_gate watchpost guard cannon_tower].freeze
    private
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
      [_('Fortifications'),posts].join(', ')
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
      index=@choose.call(_('Fortifications'),rows.map { |r| unit_line(r) })
      unless index.is_a?(Integer) && index.between?(0,rows.size-1)
        return @say.call(fortification_summary)
      end
      id=rows[index][0]
      if fortification_rows.any? { |r| r[0]==id }
        finish_selection(@view.directory_select([id]))
      else
        @say.call(_('That unit is no longer available.'))
      end
    end
  end
end
