# encoding: UTF-8
# frozen_string_literal: true
require_relative '../vendor/unicode_normalize/normalize'
module GameRoomRTS
  class PresentationSettings
    PATH='sound_rts_presentation.json'.freeze
    attr_reader :group_building_orders
    def initialize(program)
      @program=program
      data=program.respond_to?(:read_json) ? program.read_json(PATH,default:{}) : {}
      @group_building_orders=!data.is_a?(Hash) || data['group_building_orders']!=false
    end
    def save_grouping(value)
      @program.update_json(PATH,default:{}) do |data|
        raise IOError,'Invalid Sound RTS preferences' unless data.is_a?(Hash)
        data['group_building_orders']=value
      end
      @group_building_orders=value
    end
  end

  module BuildingMenu
    using GameRoomLocalization::Translations
    private
    def building_choice?(choice)
      choice.first==:build || choice.first==:unavailable_plan && choice[1].first==:build
    end
    def grouped_building_orders(options)
      return options unless @presentation&.group_building_orders
      builders=options.select { |c| building_choice?(c) }.flat_map(&:last).uniq
      return options if builders.empty?
      inserted=false
      options.filter_map do |choice|
        next choice unless building_choice?(choice)
        next if inserted
        inserted=true
        [:building_menu,nil,builders]
      end
    end
    def choose_building(flags=0)
      options=order_options
      options=(options+unavailable_plans(options)).select { |c| building_choice?(c) }
      options.sort_by! do |choice|
        kind=choice.first==:build ? choice[1].first : choice[1][1]
        UnicodeNormalize.normalize(label(kind),:nfd).gsub(/\p{Mn}/,'').downcase.tr('ł','l')
      end
      return @say.call(_('No orders of this kind are available here.')) if options.empty?
      labels=options.map do |choice|
        next plan_details(choice[1]) if choice.first==:unavailable_plan
        # The building name comes first for native letter navigation.
        text=order_label(choice)
        prefix=_('Build: %{name}') % {name:label(choice[1].first)}
        text.start_with?(prefix) ? label(choice[1].first)+text[prefix.length..] : text
      end
      sector=@view.sector
      index=@choose.call(p_('Sound RTS orders','Building'),labels)
      unless index.is_a?(Integer) && index.between?(0,options.size-1)
        return @say.call(describe_selection)
      end
      selected=options[index]
      return @say.call(plan_details(selected[1])) if selected.first==:unavailable_plan
      current=order_options.find { |c| picked_order?(c,order_signature(selected)) }
      return @say.call(_('That order is no longer available.')) unless current && @view.sector==sector
      issue_order(current,flags)
    end
    def building_settings
      values=[@presentation.group_building_orders,!@presentation.group_building_orders]
      index=@choose.call(_('Group building orders'),values.map { |v| v ? _('Enabled') : _('Disabled') })
      return @say.call(describe_selection) unless [0,1].include?(index)
      value=values[index]
      EltenAPI::Tasks.run(title:_('Saving settings'),ui: :none,cancellable:false) { @presentation.save_grouping(value) }
      @chosen_order=nil
      @say.call([value ? _('Building orders grouped.') : _('Building orders expanded.'),describe_selection].join(' '))
    rescue IOError,SystemCallError
      @say.call(_('The setting could not be saved.'))
    end
  end
end
