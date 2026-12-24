# frozen_string_literal: true
require_relative '../game_room_localization'
require_relative '../context_help'

module GameRoomPowerEmpires
  # The native Form handles Tab before giving the focused grid an update.
  # Tab (including Ctrl+Tab) belongs to the map. Alt+M switches between
  # map and ordinary table controls without rebuilding either.
  module MapTabRouting
    using GameRoomLocalization::Translations
    # The native quick action dispatcher runs before Form#update. Let only
    # the map's own handler run its F keys; global bindings return in chat.
    MAP_FUNCTION_KEYS=[7,8,9,10,11,15,-15].freeze
    MAP_KEY_HANDLED=GameRoomUI::HotkeyAction.new(-> {}).freeze
    def get_tips
      super.to_a+[GameRoomContextHelp.shortcut_tip('Alt+M',_('Switch between the battle map and table controls'))]
    end
    def game_room_hotkey_action(key)
      return MAP_KEY_HANDLED if fields[index].is_a?(MapGrid) && !game_room_background_help? && MAP_FUNCTION_KEYS.include?(key)
      super
    end
    def update
      g=fields[index]
      active=!game_room_background_help?
      toggle=active && keyboard_binding_pressed?([:m,:option],first:true)
      cancel_pending_alt_menu if toggle
      if g.is_a?(MapGrid) && active
        @power_empires_escape_owned=g.escape_context? && keyboard_binding_pressed?([27])
        g.table_field_request=:chat if keyboard_binding_pressed?([118],first:true)
        g.table_field_request=:players if keyboard_binding_pressed?([122],first:true)
      end
      super
      return unless toggle || (g.is_a?(MapGrid) && g.table_field_request)
      names=fields.compact
      if toggle
        map=g.is_a?(MapGrid) ? g : names.find { |f| f.is_a?(MapGrid) }
        return unless map
        if g.equal?(map)
          target=@power_empires_last_table_field if names.include?(@power_empires_last_table_field)
          target ||= power_empires_chat_field(names) || names.find { |f| f!=map }
        else
          @power_empires_last_table_field=g
          target=map
        end
      elsif g.is_a?(MapGrid) && (want=g.table_field_request)
        g.table_field_request=nil
        if want==:players
          players=names.find { |f| f.is_a?(ListBox) && !f.is_a?(MapGrid) }
          players ? g.trigger(:read_players,players.options.join(', ')) : g.trigger(:field_unavailable)
          return
        end
        target=power_empires_chat_field(names)
      else
        return
      end
      return g.trigger(:field_unavailable) unless target
      self.index=fields.index(target)
      focus
    ensure
      @power_empires_escape_owned=nil
    end
    def power_empires_chat_field(names)
      names.find { |f| f.is_a?(EditBox) && (f.flags.to_i & EditBox::Flags::ReadOnly).zero? }
    end
    private :power_empires_chat_field
    # ShortcutFormBehavior normally gives the table first refusal on every
    # key it registered. On this field the map owns its exact chords; Alt+M
    # restores normal table shortcuts, including Ctrl+T, in the other fields.
    def key_processed(key)
      field=fields[index]
      return true if field.is_a?(MapGrid) && !game_room_background_help? && field.owns_map_chord?(key)
      super
    end
    # The native global menu dispatches its accelerators before Form#update.
    # Share ownership with that menu and F1 help, not only the form handler.
    def game_room_invitation_shortcut?
      !fields[index].is_a?(MapGrid) || game_room_background_help?
    end
    def key_pressed?(key, **flags)
      return false if key==:key_escape && @power_empires_escape_owned
      if key==9 && fields[index].is_a?(MapGrid)
        return false if raw_key_pressed?(9)
      end
      return false if key==:key_enter && fields[index].is_a?(MapGrid)
      super
    end
    private :key_pressed?
  end

  module MapKeys
    using GameRoomLocalization::Translations
    GROUP_INTERVAL_MS=700
    GROUP_LETTERS=[:f,:g,:k,:l,0xBA].freeze
    def self.subgroup_key?(action,source)
      GROUP_LETTERS.include?(Array(source).first) && action.to_s.start_with?('local_type','global_type')
    end
    private
    def selection_clock_ms
      Process.clock_gettime(Process::CLOCK_MONOTONIC,:millisecond)
    end
    # Count real taps at input time, even while the remote roster is loading.
    # The upper row's Ctrl shortcuts continue to select the entire family.
    def dispatch_map_key(key,source)
      if MapKeys.subgroup_key?(key,source)
        now=selection_clock_ms
        same=@group_key==key && @group_sector==@view.sector && now-@group_time<=GROUP_INTERVAL_MS
        @group_taps=same ? @group_taps+1 : 0
        @group_key,@group_sector,@group_time=key,@view.sector,now
      else
        @group_key=nil
      end
      dispatch(key)
    end

    def bind_map_keys
      bind=->(source,action){ @grid.bind_action(action,key:source) }
      tips=[]
      tip=->(keys,label){ tips<<GameRoomContextHelp.shortcut_tip(keys,label) }
      pair=->(key,action,reverse,keys,description){
        bind.call(key,action);bind.call([key,:shift],reverse);tip.call(keys,description)
      }
      single=->(key,action,keys,description){bind.call(key,action);tip.call(keys,description)}
      bind_selection_keys(bind, tip, single, pair)
      pair.call(:a,:next_order,:prev_order,'A / Shift+A',_('Browse orders for the selection'))
      bind.call([:a,:control],:next_unavailable);bind.call([:a,:control,:shift],:prev_unavailable)
      tip.call('Ctrl+A / Ctrl+Shift+A',_('Browse unavailable orders'))
      single.call(:enter,:validate,'Enter',_('Give the chosen order or take control of the indicated unit'))
      single.call([:enter,:shift],:queue_order,'Shift+Enter',_('Add the chosen order to the queue'))
      bind.call([:enter,:control],:force_order);bind.call([:enter,:control,:shift],:force_queue)
      tip.call('Ctrl+Enter / Ctrl+Shift+Enter',_('Give a priority order now or add it to the queue'))
      single.call(8,:use_target,'Backspace',_('Use the selected object or move to this sector'))
      bind.call([8,:shift],:queue_default);bind.call([8,:control],:force_default);bind.call([8,:control,:shift],:force_queue_default)
      tip.call('Shift+Backspace',_('Queue the default order for the target'))
      tip.call('Ctrl+Backspace / Ctrl+Shift+Backspace',_('Give or queue the default order with priority'))
      single.call([:r,:option],:repeat_order,'Alt+R',_('Select the last order again'))
      single.call([:a,:option],:pick_mnemonic,'Alt+A',_('Choose an order by letter'))
      bind.call([:g,:option],:repeat_now);bind.call([:g,:option,:shift],:repeat_queue)
      tip.call('Alt+G / Alt+Shift+G',_('Repeat an order, or queue it; targeted orders still need a target'))
      single.call(:space,:unit_status,'Space',_('Locate and inspect the selection'))
      single.call(:v,:health,'V',_('Health, mana, passengers, research and upgrade progress'))
      single.call(:b,:inspect,'B',_('Inspect this sector'))
      single.call([:b,:shift],:directory,'Shift+B',_('Find a unit or building'))
      single.call([:k,:shift],:plans,'Shift+K',_('Costs and requirements'))
      single.call(:z,:gold,'Z',_('Gold'))
      materials=@view.economy&.key?(:stone) ? [_('Timber'),_('Stone')].join(', ') : _('Timber')
      single.call(:x,:wood,'X',materials)
      single.call(:c,:housing,'C',_('Housing'))
      single.call(:m,:move,'M',_('Move here'))
      single.call([:m,:shift],:waypoint,'Shift+M',_('Add this sector to the route'))
      bind.call(:home,:louder);bind.call(107,:louder);bind.call(:end,:quieter);bind.call(109,:quieter)
      tip.call('Home / End / Num+ / Num−',_('Adjust battlefield sound volume'))
      single.call([:home,:shift],:follow,'Shift+Home',_('Follow the selected unit'))
      single.call([:space,:control],:immersion,'Ctrl+Space',_('Listen from the selected unit'))
      single.call(27,:escape_map,'Esc',_('Cancel the current order, view or target'))
      single.call([:f3,:option],:battle_clock,'Alt+F3',_('Elapsed battle time'))
      single.call([:f3,:control],:toggle_bell,'Ctrl+F3',_('Toggle the minute bell'))
      single.call([:f3,:control,:shift],:toggle_tick,'Ctrl+Shift+F3',_('Toggle audible simulation ticks'))
      bind.call(121,:battle_menu);bind.call([:c,:control],:battle_menu)
      tip.call('F10 / Ctrl+C',_('Open the battle menu'))
      single.call([121,:option],:end_battle,'Alt+F10',_('Open battle ending options')) if @skirmish
      if @seat.respond_to?(:practice_allowed?) && @seat.practice_allowed?
        single.call([122,:option],:practice_view,'Alt+F11',_('Choose the map view'))
      end
      tip.call('F7',_('Open the table chat'))
      tip.call('F11',_('Read the names of the players'))
      tip.call('Ctrl',_('Examine the indicated object or sector'))
      single.call(:f8,:zoom,'F8',_('Explore inside the sector'))
      single.call(:f9,:objective,'F9',_('Current objective'))
      bind_event_channel_keys(single)
      @landmarks=[
        [:page_down,:page_up,:scouted,'Page Down / Page Up',_('Visible sectors')],
        [[:page_down,:shift],[:page_up,:shift],:resources,'Shift+Page Down / Page Up',_('Known deposits')],
        [[:page_down,:control],[:page_up,:control],:enemy,'Ctrl+Page Down / Page Up',_('Visible enemies')],
        [[:page_down,:option],[:page_up,:option],:unexplored,'Alt+Page Down / Page Up',_('Unexplored sectors')]]
      @landmarks.each do |forward,back,kind,keys,name|
        bind.call(forward,:"next_#{kind}");bind.call(back,:"prev_#{kind}");tip.call(keys,name)
      end
      (1..5).each do |n|
        bind.call(n.to_s,:"portion#{n}");bind.call([n.to_s,:control],:"global_portion#{n}")
      end
      tip.call('1–5',_('Group matching units here: all, half, a third, a quarter or a fifth'))
      tip.call('Ctrl+1–5',_('Group that share across the map'))
      single.call('0',:ungroup,'0',_('Keep one unit from the selection'))
      (6..9).each do |n|
        bind.call(n.to_s,:"group#{n}");bind.call([n.to_s,:control],:"store#{n}");bind.call([n.to_s,:shift],:"extend#{n}")
      end
      tip.call('Ctrl+6–9',_('Save the selection as a group'))
      tip.call('6–9',_('Select a saved group'))
      tip.call('Shift+6–9',_('Add the selection to a group'))
      tip.call(_('Ctrl+arrows / Ctrl+Shift+arrows'),_('Explore across blocked passages without moving units'))
      [_('Arrows: explore one sector.'), _('Shift+arrows: move the map cursor five sectors.'), *tips].each { |s| @grid.add_tip(s) }
    end

    def bind_selection_keys(bind, tip, single, pair)
      pair.call(:tab,:next_object,:previous_object,'Tab / Shift+Tab',_('Browse objects in this sector'))
      bind.call([:tab,:control],:useful_target);bind.call([:tab,:control,:shift],:previous_useful)
      tip.call('Ctrl+Tab / Ctrl+Shift+Tab',_('Browse useful targets'))
      tip.call('Alt+M',_('Switch between the battle map and table controls'))
      pair.call(:w,:buildings,:previous_building,'W / Shift+W',_('Select a building or Fortifications; Enter opens the group'))
      single.call([:w,:control],:all_buildings,'Ctrl+W',_('Include buildings without orders'))
      single.call([:w,:option],:idle_building,'Alt+W',_('Select an idle building'))
      pair.call(:e,:worker_one,:worker_prev,'E / Shift+E',_('Select one worker'))
      single.call([:e,:option],:idle,'Alt+E',_('Next idle worker'))
      bind.call([:e,:option,:shift],:idle_prev)
      bind.call(0xDE,:idle)
      bind.call([0xDE,:control],:all_idle);bind.call([:e,:control,:option],:all_idle);bind.call([:d,:control,:option],:all_idle)
      tip.call("Ctrl+Alt+E / Ctrl+Alt+D / Ctrl+'",_('Select all idle workers'))
      tip.call("'",_('Next idle worker'))
      pair.call(:q,:local_one,:local_prev,'Q / Shift+Q',_('Select one unit here'))
      bind.call([:q,:control],:any_one);bind.call([:q,:control,:shift],:any_prev)
      tip.call('Ctrl+Q / Ctrl+Shift+Q',_('Select one unit anywhere'))
      single.call(0xDC,:command_object,'\\',_('Take control of the indicated unit'))
      single.call(:d,:local_workers,'D',_('Select workers in this sector'))
      single.call([:d,:option],:local_idle,'Alt+D',_('Select idle workers in this sector'))
      bind.call([:d,:control],:all_workers);bind.call([:e,:control],:all_workers)
      tip.call('Ctrl+D / Ctrl+E',_('Select all workers'))
      single.call([:j,:option],:local_idle_catapults,'Alt+J',_('Select idle catapults in this sector'))
      single.call([:j,:control,:option],:all_idle_catapults,'Ctrl+Alt+J',_('Select all idle catapults'))
      single.call(:s,:local_troops,'S',_('Select troops in this sector'))
      single.call([:s,:shift],:local_all,'Shift+S / Alt+S',_('Select workers and troops here'))
      bind.call([:s,:option],:local_all);bind.call([:s,:control],:all_troops)
      bind.call([:s,:control,:shift],:all_mobile);bind.call([:s,:control,:option],:all_mobile)
      tip.call('Ctrl+S',_('Select all troops'))
      tip.call('Ctrl+Shift+S / Ctrl+Alt+S',_('Select all workers and troops'))
      types=%i[r t y u i o p]
      local=[:f,:g,:h,:j,:k,:l,0xBA]
      types.each_with_index do |key,i|
        bind.call(key,:"one_type#{i}");bind.call([key,:shift],:"prev_type#{i}");bind.call(local[i],:"local_type#{i}")
        bind.call([key,:control],:"global_type#{i}");bind.call([local[i],:control],:"global_type#{i}")
      end
      tip.call('R T Y U I O P',_('Select one unit: infantry, archer, rider, catapult, dragon, spellcaster, vehicle; Shift goes back'))
      tip.call('F G H J K L ;',_('Select all in this sector: infantry, archers, riders, catapults, dragons, spellcasters, vehicles'))
      tip.call('Ctrl+R T Y U I O P / Ctrl+F G H J K L ;',_('Select that unit type across the map'))
      tip.call('F G K L ;',_('Repeat within 0.7 seconds to select subgroups, also with Ctrl. Dragons go from oldest to youngest.'))
      single.call([:p,:option],:local_vehicles,'Alt+P',_('Cycle through vehicle types in this sector'))
      single.call([:p,:option,:shift],:global_vehicles,'Alt+Shift+P',_('Cycle through vehicle types across the map'))
    end

    def bind_event_channel_keys(single)
      single.call([0xBD,:control],:older_alert,'Ctrl+-',_('Previous event in this channel'))
      single.call([0xBB,:control],:newer_alert,'Ctrl+=',_('Next event in this channel'))
      single.call([0xBD,:control,:shift],:previous_channel,'Ctrl+Shift+-',_('Previous event channel'))
      single.call([0xBB,:control,:shift],:next_channel,'Ctrl+Shift+=',_('Next event channel'))
    end
  end
end
