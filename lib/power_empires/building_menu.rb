# encoding: UTF-8
# frozen_string_literal: true
require_relative '../vendor/unicode_normalize/normalize'
require_relative 'storage'
module GameRoomPowerEmpires
  class PresentationSettings
    PATH='power_empires_presentation.json'.freeze
    attr_reader :group_building_orders
    def initialize(program)
      @program=program
      data=program.respond_to?(:read_json) ? Storage.read(program,PATH) : {}
      @group_building_orders=!data.is_a?(Hash) || data['group_building_orders']!=false
    end
    def save_grouping(value)
      @program.update_json(PATH,default:{}) do |data|
        raise IOError,'Invalid Power Empires preferences' unless data.is_a?(Hash)
        data['group_building_orders']=value
      end
      @group_building_orders=value
    end
  end

  module BuildingMenu
    using GameRoomLocalization::Translations
    # Development order is independent of the interface language. Native
    # letter navigation still uses the translated building names.
    BUILDING_ORDER=%i[hall great_hall farm pig_farm mill barracks orc_barracks forge
      earthwork gate watchpost shipyard stables workshop temple tower rune_circle crypt lair].freeze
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
      options=options.each_with_index.sort_by do |choice,i|
        kind=choice.first==:build ? choice[1].first : choice[1][1]
        [BUILDING_ORDER.index(kind) || BUILDING_ORDER.size,i]
      end.map!(&:first)
      return @say.call(_('No orders of this kind are available here.')) if options.empty?
      sector=@view.sector
      selected=choose_building_catalog(options)
      return @say.call(describe_selection) unless selected
      return @say.call(plan_details(selected[1])) if selected.first==:unavailable_plan
      current=order_options.find { |c| picked_order?(c,order_signature(selected)) }
      return @say.call(_('That order is no longer available.')) unless current && @view.sector==sector
      issue_order(current,flags)
    end
    def building_choice_label(choice)
      return plan_details(choice[1]) if choice.first==:unavailable_plan
      text=order_label(choice)
      prefix=_('Build: %{name}') % {name:label(choice[1].first)}
      text.start_with?(prefix) ? label(choice[1].first)+text[prefix.length..] : text
    end
    def choose_building_catalog(options)
      available=options.select { |c| c.first==:build }
      catalogs=[available,options]
      headers=[_('Building: available. Tab: all buildings.'),_('Building: all. Tab: available buildings.')]
      choose_tabbed_catalog(catalogs,headers,_('No buildings are available here. Tab: all buildings.')) { |c| building_choice_label(c) }
    end
    def choose_tabbed_catalog(catalogs,headers,empty_label)
      lists=catalogs.each_with_index.map do |choices,i|
        ListBox.new(choices.map { |c| yield c },header:headers[i],quiet:true,empty_label:empty_label)
      end
      accept=Button.new(_('Select')); cancel=Button.new(_('Cancel'))
      form=GameRoomUI::Form.new([*lists,accept,cancel],program:@program,quiet:true)
      form.accept_button=accept; form.cancel_button=cancel
      form.hide(accept); form.hide(cancel)
      selected=nil
      accept.on(:press) do
        next unless form.index.between?(0,1)
        index=lists[form.index].index
        next unless index && index>=0 && (selected=catalogs[form.index][index])
        form.resume
      end
      cancel.on(:press) { form.resume }
      form.wait
      selected
    ensure
      EltenAPI::KeyboardState.clear_current_frame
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
