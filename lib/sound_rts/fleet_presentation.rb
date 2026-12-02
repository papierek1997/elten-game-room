# encoding: UTF-8
# frozen_string_literal: true
require_relative '../game_room_localization'
module GameRoomRTS
  module FleetPresentation
    using GameRoomLocalization::Translations
    private
    def fleet_label(kind)
      case kind
      when :earthwork then _('Earthwork')
      when :incendiary then _('Incendiary arrows')
      when :hull then _('Reinforced hulls')
      when :fireproof then _('Ship fire protection')
      when :deck_positions then _('Ship firing positions')
      when :air_hull then _('Reinforced air transports')
      when :air_fireproof then _('Air transport fire protection')
      when :air_positions then _('Air transport firing positions')
      end
    end

    def deck_mode_label(mode)
      case mode
      when :default then _('Default crew')
      when :archers then _('Archers only')
      when :mixed then _('Mixed crew')
      when :magic then _('Magic only')
      end
    end

    def fleet_action_label(choice)
      op,target,ids=choice
      case op
      when :pause_research then _('Pause research')
      when :resume_research then _('Resume research')
      when :pause_upgrade then _('Pause building upgrade')
      when :resume_upgrade then _('Resume building upgrade')
      when :cancel_refit then _('Cancel retrofitting')
      when :refit
        row=@seat.roster.find { |r| r[0]==ids.first }
        g,w=FleetRules.retrofit_price(row[1],target)
        _('Retrofit: %{name}. Gold %{gold}, timber %{wood}') % {name:label(target),gold:g,wood:w}
      when :deck_mode then _('Change crew mode: %{mode}') % {mode:deck_mode_label(target)}
      when :deck_crew then _('Firing-position crew')
      when :deck_assign then _('Position %{number}: %{unit}') % {number:target[0]+1,unit:own_label(target[1])}
      when :deck_cast then _('Cast from transport: %{spell}') % {spell:label(target.first)}
      end
    end

    def fleet_activity(task)
      case task.first
      when :paused_research then _('Research paused: %{name}') % {name:label(task[1].to_sym)}
      when :paused_upgrade then _('Upgrade paused')
      when :refit then _('Retrofitting: %{name}') % {name:label(task[1].to_sym)}
      when :deck_cast then _('Preparing spell: %{name}') % {name:label(task[1].to_sym)}
      end
    end

    def fleet_alert(what,kind,place)
      text=case what
        when :retrofitted then _('%{name}: retrofit complete at %{place}.')
        when :fire then _('%{name}: fire at %{place}.')
        when :panic then _('%{name}: panic at %{place}.')
        when :retreat then _('%{name}: retreat at %{place}.')
        when :spell_failed then _('%{name}: casting failed at %{place}.') end
      text % {name:label(kind),place:place} if text
    end

    def fleet_details(rows)
      return [] unless rows.one? && @seat.respond_to?(:fleet_status)
      state=@seat.fleet_status(rows.first[0])
      return [] unless state
      words=[]
      words<<(_('Equipment: %{names}') % {names:state[:equipment].map { |k| label(k) }.join(', ')}) unless state[:equipment].empty?
      if (state[:equipment]&%i[deck_positions air_positions]).any?
        words<<deck_mode_label(state[:mode])
        state[:slots].each_with_index do |slot,i|
          next unless slot
          words<<(_('Position %{number}: %{unit}') % {number:i+1,unit:own_label(slot[0])})
        end
        words<<(_('Risk of missing: %{percent} percent') % {percent:state[:risk]})
      end
      words
    end

    def display_maximum_health(row)
      status=@seat.fleet_status(row[0]) if @seat.respond_to?(:fleet_status)
      return FleetRules::HULL.fetch(row[1]).first if status && (status[:equipment]&%i[hull air_hull]).any?
      World::TROOPS[row[1]]&.first || World::BUILDINGS.fetch(row[1])[3]
    end

    def health_readout(rows)
      return _('Nothing selected.') if rows.empty?
      maximum=rows.sum { |r| display_maximum_health(r) }.ceil
      words=[_('Health: %{current} of %{maximum}.') % {current:rows.sum { |r| r[3] },maximum:maximum}]
      task=rows.first[5] if rows.one?
      task=task[4] if task && task[4].is_a?(Array) && task[4][0].to_s=='paused_upgrade'
      if task && %w[upgrade paused_upgrade].include?(task.first.to_s) && task[2].is_a?(Integer)
        words<<(_('Upgrade: %{percent}%%.') % {percent:task[2]})
      end
      words.join(' ')
    end
  end
end
