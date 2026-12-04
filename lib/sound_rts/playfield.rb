# encoding: UTF-8
# frozen_string_literal: true
require_relative 'controls'
require_relative 'field_navigation'
require_relative 'map_keys'
require_relative 'keyboard_commands'
require_relative 'alerts'
require_relative '../game_room_localization'
require_relative '../context_help'
require_relative 'fleet_presentation'
require_relative 'fleet_menus'
require_relative 'battle_messages'
require_relative 'practice_view'
require_relative 'building_menu'
require_relative 'worker_menu'
require_relative 'fortification_menu'

module GameRoomRTS
  # Use ELTEN's actual grid for navigation, braille, focus and context menus.
  # Do not consume keys globally, or rebuild 4,096 labels every tick.
  class MapGrid < GridBox
    attr_writer :north_up
    attr_accessor :detail
    attr_accessor :table_field_request,:map_owner
    def escape_context?; @map_owner && @map_owner.escape_context?; end
    def coordinate_label(x=@x,y=@y); super(x,@north_up ? @height-1-y : y); end
    # ELTEN reads a new cell at the end of update, including after a game
    # shortcut jumps the cursor. The selection already spoke its name and
    # location. Keep the native Braille refresh, but do not interrupt it
    # with a second spoken terrain/coordinate. Arrow exploration is unchanged.
    def update
      @in_map_update=true
      # A table can attach the new map with silent focus. Its first active
      # input update still owns one opening; background progress never does.
      @map_owner.introduce if @map_owner&.introduction_pending?
      # A modifier used in a chord must never also examine or interrupt.
      # Only inspect frames while a modifier is a candidate for a solo tap.
      if raw_key_first_pressed?(17) || raw_key_first_pressed?(16) || raw_key_first_pressed?(18)
        @modifier_tap=[17,16,18].find { |k| raw_key_first_pressed?(k) }
        if @modifier_tap!=17 && @map_owner&.reviewing_alert?
          cancel_pending_alt_menu if @modifier_tap==18
          @map_owner.dispatch(:hush_history)
          @modifier_tap=nil
        end
      end
      if @modifier_tap
        state=::EltenAPI::KeyboardState.current
        @modifier_tap=nil if state.held.each_index.any? { |i| (state.held[i] || state.first_pressed[i]) && i!=@modifier_tap && !i.between?(160,165) }
        if @modifier_tap && raw_key_released?(@modifier_tap)
          k=@modifier_tap
          @modifier_tap=nil
          @map_owner&.dispatch(k==17 ? :examine : :hush_history)
        end
      end
      super
    ensure
      @in_map_update=@selection_jump=@arrow_move=false
    end
    def jump_to(x,y)
      @selection_jump=true if @in_map_update && [self.x,self.y]!=[x,y]
      self.x,self.y=x,y
    end
    def selection_jump?; !!@selection_jump; end
    def blur
      @modifier_tap=nil
      super
    end
    def key_processed(key)
      owns_map_chord?(key) || super
    end
    def owns_map_chord?(key)
      entries=@by_key && @by_key[keyboard_code(action_key_value(key)).first]
      entries && entries.any? { |source,_| action_source_pressed?(source) }
    end
    def index_map_keys
      @by_key=@action_bindings.group_by { |source,_| keyboard_code(action_key_value(action_source_key(source))).first }
    end
    def arrow_move?; !!@arrow_move; end
    # Unlike a menu accelerator, an unbound Ctrl+letter must not trigger
    # the bare letter's map action as well as a table shortcut.
    def action_source_pressed?(source)
      return super if source.is_a?(Array)
      keyboard_binding_pressed?([action_key_value(source)])
    end
    private :action_source_pressed?
    def pressed_action_binding
      pressed=::EltenAPI::KeyboardState.current.pressed
      return unless pressed.include?(true)
      if @map_owner&.mnemonic_pending?
        letter=(65..90).find { |n| keyboard_binding_pressed?([n]) }
        if letter
          @map_owner.mnemonic_letter(letter.chr.downcase)
          return nil
        end
      end
      return super unless @by_key
      @by_key.each do |code,entries|
        next unless code && pressed[code]
        hit=entries.find { |source,_| action_source_pressed?(source) }
        if hit
          cancel_pending_alt_menu if Array(hit.first).include?(:option)
          return hit
        end
      end
      nil
    end
    private :pressed_action_binding
    def focus(index=nil,count=nil,spk=true,include_header:true)
      opening=spk && include_header && @map_owner&.introduction_pending?
      super(index,count,opening || @selection_jump && !include_header ? false : spk,include_header:include_header)
      @map_owner.introduce if opening
    end
    def move_by(dx,dy)
      return if @map_owner&.turn_listener(dx,dy)
      trigger(:manual_pan)
      if @detail && !modifier_held?(:shift)
        trigger(:detail_move,dx,dy)
        return
      end
      stride = modifier_held?(:shift) ? 5 : 1
      stride=@map_owner.pan_steps(dx,dy,stride) if @map_owner && !modifier_held?(:control)
      return if stride.zero?
      @arrow_move=true if @in_map_update
      super((@x+dx*stride)%@width-@x,(@y+dy*stride)%@height-@y)
    end
  end

  class Playfield
    include BattleMessages
    include PracticeMapMenu
    include FleetPresentation
    include FleetMenus
    include BuildingMenu
    include WorkerMenu
    include FortificationMenu
    include FieldNavigation
    include MapKeys
    include KeyboardCommands
    using GameRoomLocalization::Translations
    # Resolve names in the viewer's current language, not at game boot.
    attr_reader :grid
    def cursor_sector; @view.sector; end
    def listener_sector; @ear_sector || @view.sector; end
    def navigation; [@view.navigation,@alerts,@introduced,@detail&.dup,@following,@immersed,@bearing,@battle_volume,@bell,@bell_minute]; end
    def resume_navigation(saved)
      view,@alerts,@introduced,@detail,@following,@immersed,@bearing,@battle_volume,@bell,@bell_minute=saved
      @view.resume_navigation(view)
      @soundscape.heading=@bearing if @soundscape && @immersed
      @soundscape.immersed=!!@immersed if @soundscape.respond_to?(:immersed=)
      @soundscape.volume=@battle_volume if @soundscape && @battle_volume
      update_detail
      sync_grid
    end
    def initialize(seat, announce:, choose:, objective:, confirm:, soundscape:nil, opening:nil, skirmish:false, participant_name:nil, presentation:nil, program:nil)
      @program=program
      @presentation=presentation
      @participant_name=participant_name
      @seat,@say,@choose,@objective,@confirm = seat,announce,choose,objective,confirm
      @skirmish=skirmish
      @opening=opening
      @soundscape=soundscape
      @soundscape.sector_metres=seat.sector_metres if @soundscape.respond_to?(:sector_metres=) && seat.respond_to?(:sector_metres)
      @alerts=Alerts.new
      @view = Controls.new(seat)
      @grid = MapGrid.new(seat.width,seat.height,header:_('Battle map'),quiet:true)
      @grid.map_owner=self
      @grid.north_up=seat.original_board?
      bind_map_keys
      @grid.index_map_keys
      @grid.on(:field_unavailable) { @say.call(_('This field is not available in this mission.')) }
      @grid.on(:read_players) { |(names)| @say.call(names) unless names.to_s.empty? }
      @grid.on(:manual_pan) { @alerts.user_input(@seat.summary[:tick].to_i);@crossing_sound=nil;clear_map_intent;stop_follow }
      @grid.on(:move) do |xy|
        @pending_menu=nil
        @view.goto(xy[1]*@seat.width+xy[0])
        refresh_cell
        @soundscape&.signal(@crossing_sound) if @crossing_sound
        @crossing_sound=nil
      end
      @grid.on(:detail_move) do |delta|
        next unless @detail
        x,y=@detail.zip(delta).map { |a,b| a+b }
        dx=x.abs>1 ? x<=>0 : 0
        dy=y.abs>1 ? y<=>0 : 0
        if dx!=0 || dy!=0
          # Focus.move in the original crosses into the neighbouring
          # square's near third, including at wrapping map edges.
          @view.goto(((@view.sector/@seat.width+dy)%@seat.height)*@seat.width+(@view.sector%@seat.width+dx)%@seat.width)
          x=-dx if dx!=0
          y=-dy if dy!=0
          @grid.jump_to(@view.sector%@seat.width,@view.sector/@seat.width)
        end
        @detail=[x,y]
        update_detail
        speak_location
      end
      @grid.on(:action) { |p| dispatch(p[0]) }
      bind_battle_context
      sync_grid
    end

    def receive_notices(notices,tick:,audible:true)
      item=@alerts.ingest(notices,tick:tick,audible:audible)
      if item
        @soundscape.protect_notice if @soundscape.respond_to?(:protect_notice)
        @say.call(alert_text(item))
      end
    end
    def notice_diagnostics; @alerts.diagnostics; end
    def introduction_pending?; !@introduced; end

    def introduce
      return if @introduced
      @introduced=true
      workers=@seat.roster.count { |row| World::WORKERS.include?(row[1]) }
      opening=if workers.positive? && @seat.roster.any? { |r| [:hall,:keep,:castle,:great_hall].include?(r[1]) }
        _('Settlement at %{place}. Workers: %{count}.') % {place:coordinate,count:workers}
      else
        _('Your force starts at %{place}.') % {place:coordinate}
      end
      @say.call([@opening,opening,@objective.call].compact.join(' '))
    end

    # Called only for the asynchronous seat. Updating the grid label does not
    # focus it or repeat an earlier selection. Only an explicit inspection
    # is completed aloud once its response arrives and the field is active.
    def remote_frame(audible:true)
      # A background frame may already have consumed this revision. The
      # first audible frame still restores the actual listening point.
      follow_frame(audible:audible)
      if @remote_revision!=@seat.revision
        @remote_revision=@seat.revision
        refresh_cell
      end
      if @seat.respond_to?(:take_landmark) && (result=@seat.take_landmark)
        land_at(result.last) if audible && map_in_focus? && result.first==@view.sector
      end
      if @pending_object
        from,step,useful=@pending_object
        if !audible || !map_in_focus? || from!=@view.sector
          @pending_object=nil
        elsif @view.inspect_sector[:visibility]!=:loading
          @pending_object=@terrain_when_ready=nil
          browse_object(step,useful:useful)
        end
      end
      if @inspect_when_ready
        @terrain_when_ready=nil
        if !audible || @inspect_when_ready!=@view.sector
          @inspect_when_ready=nil
        elsif @view.inspect_sector[:visibility]!=:loading
          @inspect_when_ready=nil
          dispatch(:inspect)
        end
      end
      if @terrain_when_ready
        if !audible || !map_in_focus? || @terrain_when_ready!=@view.sector
          @terrain_when_ready=nil
        elsif (seen=location_view)[:visibility]!=:loading
          @terrain_when_ready=nil
          @say.call(sector_label(seen))
        end
      end
      if @pending_selection
        if !audible || !map_in_focus?
          @pending_selection=nil
        elsif @seat.roster_complete?
          dispatch(@pending_selection)
        end
      end
      results=@seat.respond_to?(:take_order_results) ? @seat.take_order_results : @seat.take_receipts
      results.each { |result,origin,details,flags| speak_order_result(result,flags || 0,origin,details) if audible }
      receive_notices(@seat.take_notices,tick:[@seat.summary[:tick],@seat.notice_tick].max,audible:audible)
      if @pending_menu
        key,sector,ids,until_at=@pending_menu
        if !audible || (defined?($activecontrols) && !$activecontrols.to_a.last.equal?(@grid)) ||
            @view.sector!=sector || @view.selection.map(&:first)!=ids ||
            Process.clock_gettime(Process::CLOCK_MONOTONIC)>until_at
          @pending_menu=nil
        elsif !@seat.awaiting?
          @pending_menu=nil
          dispatch(key,delayed:true)
        end
      end
    end

    def dispatch(key,delayed:false)
      return choose_practice_view if key==:practice_view
      @alerts.user_input(@seat.summary[:tick].to_i) unless delayed
      @pending_selection=nil
      return keyboard_command(:escape_map) if key==:escape_map
      if @seat.respond_to?(:roster_complete?) && !@seat.roster_complete? &&
          (key.to_s.start_with?('global_','local_','all_','one_type','prev_type') ||
           %i[any_one any_prev directory buildings previous_building].include?(key))
        clear_failed_selection
        @pending_selection=key
        return
      end
      @terrain_when_ready=nil
      @history_read=false unless [:hush_history,:older_alert,:newer_alert].include?(key)
      @pending_menu=nil
      @pending_object=nil
      @seat.cancel_landmark if @seat.respond_to?(:cancel_landmark)
      if key.to_s.match?(/\A(?:next|prev)_(?:resources|scouted|enemy|unexplored)\z/)
        direction,kind=key.to_s.split('_',2)
        return browse_landmark(kind,direction=='next' ? 1 : -1)
      end
      if %i[clear locate zoom older_alert newer_alert].include?(key)
        @target=@chosen_order=nil
        stop_follow
      end
      if (m=/\A(one|prev|local|global)_type([0-6])\z/.match(key.to_s))
        return choose_units(m[2].to_i,step:m[1]=='prev' ? -1 : 1,local:m[1]=='local',all:%w[local global].include?(m[1]))
      elsif (m=/\A(global_)?portion([1-5])\z/.match(key.to_s))
        filter=->(r){ r[2]==@view.sector && in_detail?(@seat.owned_point(r[0])) } if @detail
        return finish_selection(@view.portion(m[2].to_i,global:!!m[1],&filter))
      end
      case key
      when :useful_target,:previous_useful then browse_object(key==:useful_target ? 1 : -1,useful:true)
      when :all_idle,:local_idle,:all_workers,:all_troops,:all_mobile
        choose_units({all_idle: :idle,local_idle: :idle,all_workers: :workers,all_troops: :troops,all_mobile: :mobile}.fetch(key),local:key==:local_idle,all:true)
      when :idle_building then choose_units(:idle_building)
      when :any_one,:any_prev then choose_units(:unit,step:key==:any_one ? 1 : -1)
      when :command_object,:examine,:escape_map,:hush_history,:pick_mnemonic,:immersion,:battle_clock,:toggle_bell,:toggle_tick,:louder,:quieter,:help_next,:help_back,:battle_menu
        keyboard_command(key)
      when :worker_one,:worker_prev then choose_units(:workers,step:key==:worker_one ? 1 : -1)
      when :idle_prev then choose_units(:idle,step:-1)
      when :local_one,:local_prev then choose_units(:unit,step:key==:local_one ? 1 : -1,local:true)
      when :local_workers,:local_troops,:local_all
        choose_units({local_workers: :workers,local_troops: :troops,local_all: :mobile}.fetch(key),local:true,all:true)
      when :ungroup
        row=@view.selection.first
        finish_selection(row && @view.directory_select([row[0]]))
      when :unit_status
        return @say.call([coordinate,_('Nothing selected.')].join('. ')) if @view.selection.empty?
        row=group_head || @view.selection.first
        locate_row(row) unless choosing_destination?
        @follow_stamp=nil
        @following=row[0]
        @say.call(describe_selection(details:true))
      when :health
        @say.call(health_readout(@view.selection))
      when :gold,:wood,:housing
        e=@view.economy
        @say.call(case key
          when :gold then _('Gold: %{count}.') % {count:e[:gold]}
          when :wood then _('Timber: %{count}.') % {count:e[:wood]}
          else _('Housing: %{used} of %{total}.') % {used:e[:in_use]+e[:reserved],total:e[:housing]} end)
      when :next_order,:prev_order,:next_unavailable,:prev_unavailable,:repeat_order,:repeat_now,:repeat_queue,:validate,:queue_order,:force_order,:force_queue then browse_orders(key,delayed)
      when :next_object,:previous_object then browse_object(key==:next_object ? 1 : -1)
      when :use_target,:queue_default,:force_default,:force_queue_default
        use_target({use_target:0,queue_default:1,force_default:2,force_queue_default:3}.fetch(key))
      when :follow then toggle_follow
      else dispatch_panel_command(key, delayed)
      end
    end

    private def dispatch_panel_command(key, delayed)
      case key
      when :plans then inspect_plans
      when :end_battle
        return unless @skirmish
        return @say.call(_('You are already observing this battle.')) unless surrender_available?
        choice=@choose.call(_('End battle'),[_('Continue playing'),_('Surrender')])
        dispatch(:resign) if choice==1
      when :resign
        return unless surrender_available? && @confirm.call(_('Withdraw your army from this battle?'))
        return unless surrender_available?
        result=@seat.order(:resign,[])
        @say.call(problem(result)) unless [:ok,:queued].include?(result)
      when :zoom
        @detail=@detail ? nil : [0,0]
        update_detail
        speak_location
      when :clear
        clear_failed_selection
        @say.call(_('Nothing selected.'))
      when :locate
        sync_grid if @view.focus_selection
        @say.call(describe_selection)
      when :directory
        choose_from_roster
      when :one_unit
        rows=@view.local_units
        if rows.empty?
          @say.call(_('You have no units here.'))
          return
        end
        options=rows.map { |row| unit_line(row) }
        index=rows.size==1 ? 0 : @choose.call(_('Select one unit here'),options)
        return unless index.is_a?(Integer) && index.between?(0,rows.size-1)
        @view.select_one(rows[index][0]) ? finish_selection(true) : @say.call(_('That unit has moved.'))
      when :buildings,:previous_building
        cycle_buildings(key==:buildings ? 1 : -1)
      when :idle,:worker,:all_buildings,:forces,:previous_forces
        previous={previous_forces: :forces}
        if @view.select(previous.fetch(key,key),step:previous.key?(key) ? -1 : 1).empty?
          clear_failed_selection
          @say.call(key==:idle ? _('No idle workers.') : _('No matching units.'))
        else
          finish_selection(true)
        end
      when :economy
        e = @view.economy
        line=_('Gold: %{gold}. Timber: %{wood}. Housing: %{used} of %{total}.') %
          {gold:e[:gold],wood:e[:wood],used:e[:in_use]+e[:reserved],total:e[:housing]}
        line+=' '+(_('Stone: %{count}.') % {count:e[:stone]}) if e.key?(:stone)
        @say.call(line)
      when :objective then @say.call(@objective.call)
      when :previous_channel,:next_channel
        @alerts.cycle_channel(key==:previous_channel ? -1 : 1)
        @say.call(event_channel_label(@alerts.channel))
      when :older_alert,:newer_alert
        browse_event_history(key==:older_alert ? -1 : 1)
      when :selection then @say.call(describe_selection(details:true))
      when :inspect
        inspect_current_sector
      when :orders,:gather,:move,:waypoint,:advance,:stop,:patrol,:production
        open_order_menu(key, delayed)
      else
        if (m = /\A(group|store|extend)([1-9])\z/.match(key.to_s))
          store = m[1] != 'group'
          ids = @view.group(m[2].to_i,remember:m[1]=='store',append:m[1]=='extend')
          clear_failed_selection if !store && ids.empty?
          @chosen_order=@mnemonics=nil unless store
          stop_follow unless store
          @say.call(if ids.empty? then _('Empty group.')
            elsif store then _('Group %{number} saved.') % {number:m[2]}
            else describe_selection end)
        end
      end
    end

    private
    def surrender_available?
      @skirmish && !@seat.summary[:outcome] && !@seat.roster.empty?
    end

    def bind_battle_context
      @grid.bind_context(_('Battle map')) do |menu|
        menu.option(_('Inspect this sector')) { dispatch(:inspect) }
        menu.option(_('Next object here')) { dispatch(:next_object) }
        menu.option(_('Previous object here')) { dispatch(:previous_object) }
        menu.option(_('Use the selected object')) { dispatch(:use_target) } if @target
        menu.submenu(_('Find a sector')) do |sub|
          @landmarks.each { |_,_,kind,_,name| sub.option(name) { dispatch(:"next_#{kind}") } }
        end
        menu.option(@detail ? _('Return to the map') : _('Explore inside the sector')) { dispatch(:zoom) }
        menu.option(_('Orders for the selection')) { dispatch(:orders) } unless @view.actions.empty?
        menu.option(_('Costs and requirements')) { dispatch(:plans) } unless @view.selection.empty?
        menu.option(_('Find a unit or building')) { dispatch(:directory) }
        selected=!@view.selection.empty?
        menu.submenu(_('Selection')) do |sub|
          sub.option(_('Next idle worker')) { dispatch(:idle) }
          sub.option(_('Select workers')) { dispatch(:worker) }
          sub.option(_('Select a building')) { dispatch(:buildings) }
          sub.option(_('Previous building')) { dispatch(:previous_building) }
          sub.option(_('Select troops')) { dispatch(:forces) }
          sub.option(_('Previous troop group')) { dispatch(:previous_forces) }
          sub.option(_('Select one unit here')) { dispatch(:one_unit) } unless @view.local_units.empty?
          if selected
            sub.option(_('Return to the selection')) { dispatch(:locate) }
            sub.option(@following ? _('Stop following') : _('Follow the selected unit')) { dispatch(:follow) } if @view.selection.any? { |r| World::TROOPS.key?(r[1]) }
            sub.option(_('Inspect the selection')) { dispatch(:selection) }
            sub.option(_('Clear selection')) { dispatch(:clear) }
          end
        end
        slots=@view.saved_slots
        if selected || !slots.empty?
          menu.submenu(_('Groups')) do |sub|
            sub.option(_('Select a saved group')) { choose_group('group',slots) } unless slots.empty?
            if selected
              sub.option(_('Save the selection as a group')) { choose_group('store',(6..9).to_a) }
              sub.option(_('Add the selection to a group')) { choose_group('extend',slots) } unless slots.empty?
            end
          end
        end
        menu.option(_('Resources and housing')) { dispatch(:economy) }
        menu.option(_('Current objective')) { dispatch(:objective) }
        menu.option(_('Group building orders')) { building_settings } if @presentation
        event_channel_menu(menu)
        menu.option(_('End battle')) { dispatch(:end_battle) } if surrender_available?
        if @seat.respond_to?(:practice_allowed?) && @seat.practice_allowed?
          menu.option(_('Map view')) { dispatch(:practice_view) }
        end
      end
    end

    def inspect_current_sector
      v = @view.inspect_sector
      if v[:visibility]==:loading
        @inspect_when_ready=@view.sector
        return
      end
      text = [coordinate,sector_label(v)]
      text << detail_name if @detail
      if v[:visibility]==:remembered
        (v[:last_contacts] || {}).each { |(_,kind),n| text<<(_('%{unit}: %{count}') % {unit:label(kind),count:n}) }
      end
      if v[:visibility] == :visible
        v[:counts].sort_by { |(side,kind),_| [side,kind.to_s] }.each do |(side,kind),amount|
          text << (_('%{side}: %{unit}, %{count}.') % {
            side: @seat.allied?(side) ? _('Friendly') : _('Enemy'), unit:label(kind),count:amount })
        end
        gold, wood, stone = v[:deposits]
        text << (_('Gold deposit: %{count}.') % {count:gold}) if gold.positive?
        text << (_('Timber: %{count}.') % {count:wood}) if wood.positive?
        text << (_('Stone: %{count}.') % {count:stone}) if stone && stone.positive?
        text<<(_('Free building plots: %{count}.') % {count:v[:plots]}) if v[:plots].to_i.positive?
      end
      if %i[visible remembered].include?(v[:visibility])
        if v[:exits] && !v[:exits].empty?
          exits=v[:exits].map do |dest,kind,open|
            place=@grid.coordinate_label(dest%@seat.width,dest/@seat.width)
            if !open then _('Blocked: %{place}') % {place:place}
            elsif kind==:bridge then _('Bridge to %{place}') % {place:place}
            elsif kind==:portal || kind==:teleport then _('Portal to %{place}') % {place:place}
            else place end
          end
          text<<(_('Land exits: %{places}.') % {places:exits.join(', ')})
        end
      end
      @say.call(text.join(' '))
    end

    def open_order_menu(key, delayed)
      options = order_options
      options=grouped_building_orders(options) if key==:orders
      options.select! { |c| c[0] == :work } if key == :gather
      options.select! { |c| c[0] == (key==:move && @detail ? :position : key) } if [:move,:waypoint,:advance,:stop,:patrol].include?(key)
      options.select! { |c| [:train_once,:train,:stop_training,:cancel_training,:research,:upgrade].include?(c[0]) } if key == :production
      if !delayed && [:production,:gather,:orders].include?(key) && !@view.selection.empty? &&
          @seat.respond_to?(:awaiting?) && @seat.awaiting?
        @pending_menu=[key,@view.sector,@view.selection.map(&:first),Process.clock_gettime(Process::CLOCK_MONOTONIC)+8]
        return
      elsif options.empty?
        @say.call(if @view.selection.empty? then _('Select workers, troops or a building first.')
          elsif @seat.respond_to?(:awaiting?) && @seat.awaiting? then _('Orders are loading.')
          else _('No orders of this kind are available here.') end)
      else
        index = options.size==1 && key!=:orders && !delayed ? 0 : @choose.call(_('Orders'),options.map { |c| order_label(c) })
        return unless index.is_a?(Integer) && index.between?(0,options.size-1)
        choice = options.fetch(index)
        return if choice[0] == :cancel_training && !@confirm.call(_('Cancel the last recruit?'))
        issue_order(choice)
      end
    end

    def event_channel_menu(menu)
      menu.submenu(_('Event channels')) do |sub|
        Alerts::CHANNELS.each_key do |name|
          sub.option(event_channel_label(name)) { @alerts.select_channel(name);@say.call(event_channel_label(name)) }
        end
      end
      return unless @alerts.any?
      menu.option(_('Previous event in this channel')) { dispatch(:older_alert) }
      menu.option(_('Next event in this channel')) { dispatch(:newer_alert) }
    end

    def browse_event_history(direction)
      item=@alerts.browse(direction)
      if item
        @history_read=true
        @say.call(alert_text(item))
      elsif !@alerts.any?
        @say.call(_('No events in this channel.'))
      end
    end

    def choose_units(kind,**options)
      filter=->(r){ in_detail?(@seat.owned_point(r[0])) } if @detail && options[:local]
      found=@view.keyboard_selection(kind,**options,&filter)
      clear_failed_selection unless found
      return @say.call(_('There are no troops of yours here.')) if !found && kind==:troops && options[:local]
      finish_selection(found)
    end
    def clear_failed_selection
      @fortifications_pending=false
      @view.clear
      @chosen_order=@mnemonics=nil
      stop_follow
    end
    def finish_selection(ok)
      @fortifications_pending=false
      return @say.call(_('No matching units.')) unless ok
      @chosen_order=@mnemonics=nil
      stop_follow
      @say.call(describe_selection)
    end
    def browse_orders(key,delayed)
      return choose_fortification if key==:validate && @fortifications_pending
      @fortifications_pending=false
      options=order_options
      if !delayed && !@view.selection.empty? && @seat.respond_to?(:awaiting?) && @seat.awaiting?
        @pending_menu=[key,@view.sector,@view.selection.map(&:first),Process.clock_gettime(Process::CLOCK_MONOTONIC)+8]
        return
      end
      if (flags={validate:0,queue_order:1,force_order:2,force_queue:3}[key])
        unless @chosen_order
          return keyboard_command(:command_object) if flags.zero? && @target && @target[1].first==:own
          return @say.call(_('Select workers, troops or a building first.')) if @view.selection.empty?
          return if flags.zero?
          return @say.call(_('Choose an order with A first.'))
        end
        if @chosen_order.first==:building_menu
          @chosen_order=nil
          return choose_building(flags)
        end
        if @chosen_order.first==:behavior_menu
          @chosen_order=nil
          return choose_worker_behavior
        end
        choice=options.find { |c| picked_order?(c,@chosen_order) }
        old=@chosen_order
        @chosen_order=nil
        return @say.call(plan_details(old[1])) if !choice && old[0]==:unavailable_plan
        return @say.call(_('No orders of this kind are available here.')) unless choice
        return if choice[0]==:cancel_training && !@confirm.call(_('Cancel the last recruit?'))
        return issue_order(choice,flags)
      end
      if [:repeat_order,:repeat_now,:repeat_queue].include?(key)
        choice=options.find { |c| order_signature(c).first(2)==@previous_order }
        @chosen_order=choice && order_signature(choice)
        if choice && key!=:repeat_order && targetless_order?(choice)
          return browse_orders(key==:repeat_queue ? :queue_order : :validate,true)
        end
        return @say.call(choice ? order_label(choice) : _('No orders of this kind are available here.'))
      end
      inactive=unavailable_plans(options)
      options=(%i[next_unavailable prev_unavailable].include?(key) ? inactive : options+inactive).
        each_with_index.sort_by { |(op,arg,_),i|
          type=op==:unavailable_plan ? (arg.first==:train ? :train_once : arg.first) : op
          [Controls::ORDER_INDEX.fetch(type,9.8),i]
        }.map!(&:first)
      options=grouped_building_orders(options) unless %i[next_unavailable prev_unavailable].include?(key)
      options=grouped_worker_behavior(options) unless %i[next_unavailable prev_unavailable].include?(key)
      if worker_selection?
        options=options.each_with_index.sort_by { |choice,i| [worker_order_priority(choice),i] }.map!(&:first)
      end
      if options.empty?
        @chosen_order=nil
        return @say.call(@view.selection.empty? ? _('Select workers, troops or a building first.') : _('No orders of this kind are available here.'))
      end
      i=options.index { |c| picked_order?(c,@chosen_order) }
      forward=%i[next_order next_unavailable].include?(key)
      choice=options[i ? (i+(forward ? 1 : -1))%options.size : (forward ? 0 : -1)]
      @chosen_order=order_signature(choice)
      @say.call(choice[0]==:unavailable_plan ? plan_details(choice[1]) : order_label(choice))
    end
    def unavailable_plans(options)
      rows=@view.selection
      ids=rows.map(&:first)
      present=options.to_h { |op,arg,_| [[op==:train_once ? :train : op,op==:build ? arg.first : arg],true] }
      tech=@seat.technologies
      rows.map { |r| r[1] }.uniq.flat_map { |kind| @seat.tree&.plans(kind) || [] }.uniq.filter_map do |plan|
        op,kind=plan
        next if present[[op,kind]] || (op==:research && (tech[:known].include?(kind) || tech[:researching].values.any? { |job| job.first==kind }))
        next if op==:upgrade && rows.all? { |r| upgrade_target(r[5])==kind }
        [:unavailable_plan,plan,ids]
      end
    end
    # Rebind a destination to the current cursor, but never substitute a
    # new unit, building, exit or spell for a stale selection.
    def order_signature(choice)
      cmd,arg,ids=choice
      what=case cmd
        when :move,:position,:advance,:waypoint,:patrol,:tend,:load_all,:unload,:deliver then nil
        when :rally then arg.is_a?(Array) ? arg.drop(1) : nil
        when :work,:focus_fire then arg.drop(1)
        when :build then [arg.first,arg[2]]
        when :cast,:deck_cast then arg.first==:conversion ? [arg.first,*arg.drop(2)] : [arg.first]
        else arg end
      [cmd,what,ids]
    end
    # Keep the indicated spell/building/target, not a frozen count of its
    # performers. Between A and Enter one archer can fall or start an upgrade.
    # Explicitly changing the army clears the choice; unrelated survivors
    # never silently inherit the former selection's order.
    def picked_order?(candidate,signature)
      return false unless signature
      current=order_signature(candidate)
      current[0]==signature[0] && current[1]==signature[1] &&
        (current[2]==signature[2] || current[2].intersect?(signature[2]))
    end
    def clear_map_intent
      @fortifications_pending=false
      @pending_selection=nil
      @view.object=nil
      @target=@pending_object=nil
      @seat.cancel_landmark if @seat.respond_to?(:cancel_landmark)
    end
    def issue_order(choice,flags=0)
      @chosen_order=nil
      return choose_building(flags) if choice.first==:building_menu
      return choose_worker_behavior if choice.first==:behavior_menu
      return choose_deck_crew(choice) if choice.first==:deck_crew
      return unless confirm_wall_upgrade(choice)
      origin=order_origin
      result=@view.execute(choice,flags:flags)
      @previous_order=(choice.first==:deck_assign ? [:deck_crew,nil] : order_signature(choice).first(2)) if [:queued,:ok].include?(result)
      speak_order_result(result,flags,origin,@view.confirmed_orders) unless result==:queued
      refresh_cell
    end
    def order_origin
      row=@view.selection.first
      row && [row[2],@seat.owned_point(row[0])]
    end
    def speak_order_result(result,flags,origin,details=nil)
      @soundscape && @soundscape.respond_to?(:order_reply) &&
        @soundscape.order_reply(result==:ok,origin,@view.sector,GameRoomLocalization.primary_language,@seat.height)
      if result!=:ok
        @say.call(problem(result))
      else
        names=Array(details).filter_map { |choice| action_label(choice) }.uniq
        return if names.empty?
        text=names.join('. ')
        @say.call(flags.odd? ? _('Queued: %{order}') % {order:text} : text)
      end
    end
    def update_detail
      @grid.detail=!!@detail
      @view.aim=@detail && Terrain.point(@detail[0]*33,@detail[1]*33)
      update_ears
    end
    def detail_name
      x,y=@detail
      [[_('Northwest'),_('North'),_('Northeast')],[_('West'),_('Centre'),_('East')],
        [_('Southwest'),_('South'),_('Southeast')]][y+1][x+1]
    end
    def choose_group(operation,slots)
      i=@choose.call(_('Groups'),slots.map(&:to_s))
      dispatch(:"#{operation}#{slots[i]}") if i.is_a?(Integer) && i.between?(0,slots.size-1)
    end
    def unit_line(r)
      name=_('%{unit} %{number}') % {unit:label(r[1]),number:@view.number(r)}
      place=@grid.coordinate_label(r[2]%@seat.width,r[2]/@seat.width)
      task=r[5]
      state=unit_activity(r,task)
      [name,garrison_line(r),place,state].compact.join(', ')
    end
    def garrison_line(row)
      capacity=World::TRANSPORT[row[1]] if World::BUILDINGS.key?(row[1])
      return unless capacity && !row[4]
      update_garrison_counts
      _('Posts: %{count} of %{capacity}') % {count:@garrison_counts[row[0]],capacity:capacity}
    end
    def update_garrison_counts
      stamp=[@seat.summary[:tick],@seat.summary[:sequence],(@seat.revision if @seat.respond_to?(:revision))]
      if @garrison_stamp!=stamp
        @garrison_stamp=stamp
        @garrison_counts=Hash.new(0)
        @seat.roster.each do |r|
          @garrison_counts[r[5][1]]+=World::VOLUME.fetch(r[1]) if r[5]&.first==:aboard
        end
      end
    end
    def upgrade_target(task)
      return unless task
      return task[1].to_sym if %w[upgrade paused_upgrade].include?(task[0].to_s)
      upgrade_target(task[4]) if task[4].is_a?(Array)
    end
    def unit_activity(r,task)
      if r[4] then _('Under construction')
        elsif World::WORKERS.include?(r[1]) && !task then _('Idle')
        elsif task
          case task.first
          when :gather then task[2]==0 ? _('Mining gold') : (task[2]==1 ? _('Gathering timber') : _('Gathering resources'))
          when :build then p_('Sound RTS unit activity','Building')
          when :repair,:repair_all then _('Repairing')
          when :tend then _('Working in this sector')
          when :hold then _('Holding position')
          when :block then _('Blocking the passage')
          when :focus_fire then _('Attacking: %{name}') % {name:label(task[2].to_sym)}
          when :upgrade then _('Upgrade in progress')
          when :train then [recruitment_text(task[2] || [[task[1],1]],task[3]),(research_activity([nil,nil,task[5]]) if task[5].is_a?(Array) && !task[5].empty?),(_('Upgrade paused') if task[4])].compact.join('. ')
          when :research then [research_activity(task),(_('Upgrade paused') if task[4])].compact.join('. ')
          when :cast then _('Going to cast: %{spell}, %{place}.') % {spell:label(task[1].to_sym),place:@grid.coordinate_label(task[2]%@seat.width,task[2]/@seat.width)}
          when :paused_research,:paused_upgrade,:refit,:deck_cast then fleet_activity(task)
          when :patrol then _('Patrolling')
          when :unload,:deliver then action_label([task.first,task[1],[r[0]]])
          when :return_delivery then _('Returning to %{place}') % {place:@grid.coordinate_label(task[1]%@seat.width,task[1]/@seat.width)}
          when :move,:advance,:position then p_('Sound RTS unit activity','Moving')
          end
        end
    end
    def choose_from_roster
      groups=@view.directory
      return @say.call(_('No matching units.')) if groups.empty?
      kinds=groups.keys.sort_by { |k| [k==:worker ? 0 : (World::TROOPS.key?(k) ? 1 : 2),label(k)] }
      names=kinds.map { |k| _('%{unit}: %{count}') % {unit:label(k),count:groups[k].size} }
      i=@choose.call(_('Find a unit or building'),names)
      return unless i.is_a?(Integer) && i.between?(0,kinds.size-1)
      rows=groups[kinds[i]].sort_by { |r| [r[2]==@view.sector ? 0 : 1,r[2],@view.number(r)] }
      ids=[rows.first[0]]
      if rows.size>1
        # Buildings have distinct production orders; never offer a nonfunctional group.
        opts=[]
        if World::TROOPS.key?(kinds[i])
          local=rows.select { |r| r[2]==@view.sector }
          opts << [_('All here: %{count}') % {count:local.size},local.map(&:first)] if local.size>1 && local.size<rows.size
          opts << [_('All on the map: %{count}') % {count:rows.size},rows.map(&:first)]
        end
        opts.concat(rows.map { |r| [unit_line(r),[r[0]]] })
        j=@choose.call(label(kinds[i]),opts.map(&:first))
        return unless j.is_a?(Integer) && j.between?(0,opts.size-1)
        ids=opts[j][1]
      end
      return @say.call(_('That unit is no longer available.')) unless @view.directory_select(ids)
      finish_selection(true)
    end
    def event_channel_label(name)
      case name
      when :all then p_('Sound RTS event channel','All')
      when :economy then p_('Sound RTS event channel','Economy')
      when :combat then p_('Sound RTS event channel','Combat')
      when :alerts then p_('Sound RTS event channel','Alerts')
      end
    end
    def alert_text(item)
      _,what,sector,kind,amount=item
      place=@grid.coordinate_label(sector % @seat.width,sector / @seat.width)
      return fleet_alert(what,kind,place) if %i[retrofitted fire panic retreat spell_failed].include?(what)
      case what
      when :defeat
        _('All your units have been defeated. You lose this match. You can still watch the remaining commanders fight.')
      when :offensive
        text=case kind
        when :ranged then _('Your troops: ranged attack at %{place}')
        when :melee then _('Your troops: melee at %{place}')
        else _('Your troops: attack at %{place}')
        end
        text % {place:place}
      when :attack
        text=case kind
        when :ranged then _('Ranged attack at %{place}')
        when :melee then _('Melee at %{place}')
        else _('Attack %{place}')
        end
        text % {place:place}
      when :under_attack then _('Attack %{place}') % {place:place}
      when :surrender,:eliminated
        name=@participant_name&.call(kind) || (_('Player %{number}') % {number:kind.to_i+1})
        (what==:surrender ? _('%{player} capitulates.') : _('%{player} defeated.')) % {player:name}
      when :queue_failed then _('A queued order at %{place} could not be carried out.') % {place:place}
      when :no_launch_space then _('No room for %{unit} at %{place}. The cost has been refunded.') % {unit:label(kind),place:place}
      when :unload_blocked then _('No room to disembark %{place}.') % {place:place}
      when :posts_full,:transport_full
        type,number,partial=kind
        name=_('%{unit} %{number}') % {unit:label(type.to_sym),number:number}
        text=(what==:posts_full ? _('%{name}: all posts are already occupied.') : _('%{name} is full.')) % {name:name}
        partial ? [_('Order partially carried out.'),text].join(' ') : text
      when :spell
        if amount>1
          _('Spell cast: %{spell}, %{place}, %{casters}.') % {spell:label(kind),place:place,casters:unit_count(Development::MAGIC.fetch(kind).first,amount)}
        else
          _('Spell cast: %{spell}, %{place}.') % {spell:label(kind),place:place}
        end
      when :sector_progress
        count=Array(kind).sum { |_,n| n.to_i }
        n_('Fighting at %{place}: %{count} more unit defeated.', 'Fighting at %{place}: %{count} more units defeated.',count) % {place:place,count:count}
      when :sector_secured then secured_sector_text(place,kind)
      when :sector_defended then secured_sector_text(place,kind,defended:true)
      when :sector_harassed then _('%{place} under repeated attack.') % {place:place}
      when :lost then _('%{name} lost at %{place}.') % {name:label(kind),place:place}
      when :losses
        _('Losses %{place}, %{units}.') % {place:place,units:neutralized_names(kind)}
      when :depleted then _('The deposit at %{place} is exhausted.') % {place:place}
      when :researched then _('Research complete: %{name}.') % {name:label(kind)}
      when :built then _('%{name} is ready at %{place}.') % {name:label(kind),place:place}
      when :trained then _('Recruited: %{name}, %{place}.') % {name:label(kind),place:place}
      end
    end
    def label(kind)
      return fleet_label(kind) if kind==:earthwork || FleetRules::TECHNOLOGIES.key?(kind)
      case kind
      when :worker then p_('Sound RTS map', 'Worker')
      when :infantry then p_('Sound RTS map', 'Infantry')
      when :archer then p_('Sound RTS map', 'Archer')
      when :rider then p_('Sound RTS map', 'Rider')
      when :catapult then p_('Sound RTS map', 'Catapult')
      when :air_transport then p_('Sound RTS map', 'Air transport')
      when :gunship then p_('Sound RTS map', 'Gunship')
      when :dragon then p_('Sound RTS map', 'Dragon')
      when :mage then p_('Sound RTS map', 'Mage')
      when :priest then p_('Sound RTS map', 'Priest')
      when :necromancer then p_('Sound RTS map', 'Necromancer')
      when :boat then p_('Sound RTS map', 'Transport boat')
      when :destroyer then p_('Sound RTS map', 'Destroyer')
      when :battleship then p_('Sound RTS map', 'Battleship')
      when :submarine then p_('Sound RTS map', 'Submarine')
      when :hall then p_('Sound RTS map', 'Town hall')
      when :keep then p_('Sound RTS map', 'Keep')
      when :castle then p_('Sound RTS map', 'Castle')
      when :farm then p_('Sound RTS map', 'Farm')
      when :barracks then p_('Sound RTS map', 'Barracks')
      when :mill then p_('Sound RTS map', 'Mill')
      when :forge then p_('Sound RTS map', 'Forge')
      when :stables then p_('Sound RTS map', 'Stables')
      when :workshop then p_('Sound RTS map', 'Workshop')
      when :lair then p_('Sound RTS map', 'Dragon nest')
      when :tower then p_('Sound RTS map', 'Mage tower')
      when :temple then p_('Sound RTS map', 'Temple')
      when :crypt then p_('Sound RTS map', 'Crypt')
      when :shipyard then p_('Sound RTS map', 'Shipyard')
      when :guard then p_('Sound RTS map', 'Guard tower')
      when :watchpost then p_('Sound RTS map', 'Scout tower')
      when :cannon_tower then p_('Sound RTS map', 'Cannon tower')
      when :wall then p_('Sound RTS map', 'Wall')
      when :gate then p_('Sound RTS map', 'Gate')
      when :massive_wall then p_('Sound RTS map', 'Fortified wall')
      when :massive_gate then p_('Sound RTS map', 'Fortified gate')
      when :dark_archer then p_('Sound RTS map', 'Dark archer')
      when :stone_golem then p_('Sound RTS map', 'Stone golem')
      when :zombie then p_('Sound RTS map', 'Zombie')
      when :skeleton then p_('Sound RTS map', 'Skeleton')
      when :peon then p_('Sound RTS map', 'Orc worker')
      when :grunt then p_('Sound RTS map', 'Orc warrior')
      when :great_hall then p_('Sound RTS map', 'Great hall')
      when :orc_barracks then p_('Sound RTS map', 'Orc barracks')
      when :pig_farm then p_('Sound RTS map', 'Pig farm')
      when :meadow then p_('Sound RTS map', 'Meadow')
      when :dense_forest then p_('Sound RTS map', 'Dense forest')
      when :ocean then p_('Sound RTS map', 'Ocean')
      when :plain then p_('Sound RTS map', 'Plain')
      when :forest then p_('Sound RTS map', 'Forest')
      when :mountain then p_('Sound RTS map', 'Mountain')
      when :pass then p_('Sound RTS map', 'Pass')
      when :bridge then p_('Sound RTS map', 'Bridge')
      when :ford then p_('Sound RTS map', 'Ford')
      when :marsh then p_('Sound RTS map', 'Marsh')
      when :lake then p_('Sound RTS map', 'Lake')
      when :sea then p_('Sound RTS map', 'Sea')
      when :river then p_('Sound RTS map', 'River')
      when :steel then p_('Sound RTS map', 'Steel weapons')
      when :mail then p_('Sound RTS map', 'Mail armour')
      when :shafts then p_('Sound RTS map', 'Reinforced arrows')
      when :longbows then p_('Sound RTS map', 'Longbows')
      when :horseshoes then p_('Sound RTS map', 'Horseshoes')
      when :restoration then p_('Sound RTS map', 'Restoration')
      when :recall then p_('Sound RTS map', 'Recall')
      when :storm then p_('Sound RTS map', 'Storm')
      when :blight then p_('Sound RTS map', 'Blight')
      when :vision then p_('Sound RTS map', 'Reveal this sector')
      when :raise_dead then p_('Sound RTS map', 'Raise the dead')
      when :resurrection then p_('Sound RTS map', 'Resurrection')
      when :exorcism then p_('Sound RTS map', 'Exorcism')
      when :conversion then p_('Sound RTS map', 'Conversion')
      when :summon_dragon then p_('Sound RTS map', 'Summon dragons')
      when :leathers then p_('Sound RTS map', 'Archer armour')
      else raise KeyError, "unknown Sound RTS label: #{kind.inspect}"
      end
    end
    # Category names follow the total count, so they do not carry object IDs.
    # Resolve them at presentation time, including after a language change.
    def group_label(kind)
      return label(kind) if kind==:earthwork
      case kind
      when :worker then p_('Sound RTS group', 'workers')
      when :infantry then p_('Sound RTS group', 'infantry')
      when :archer then p_('Sound RTS group', 'archers')
      when :rider then p_('Sound RTS group', 'riders')
      when :catapult then p_('Sound RTS group', 'catapults')
      when :air_transport then p_('Sound RTS group', 'air transports')
      when :gunship then p_('Sound RTS group', 'gunships')
      when :dragon then p_('Sound RTS group', 'dragons')
      when :mage then p_('Sound RTS group', 'mages')
      when :priest then p_('Sound RTS group', 'priests')
      when :necromancer then p_('Sound RTS group', 'necromancers')
      when :boat then p_('Sound RTS group', 'transport boats')
      when :destroyer then p_('Sound RTS group', 'destroyers')
      when :battleship then p_('Sound RTS group', 'battleships')
      when :submarine then p_('Sound RTS group', 'submarines')
      when :dark_archer then p_('Sound RTS group', 'dark archers')
      when :stone_golem then p_('Sound RTS group', 'stone golems')
      when :zombie then p_('Sound RTS group', 'zombies')
      when :skeleton then p_('Sound RTS group', 'skeletons')
      when :peon then p_('Sound RTS group', 'orc workers')
      when :grunt then p_('Sound RTS group', 'orc warriors')
      else label(kind)
      end
    end
    def coordinate; @grid.coordinate_label; end
    def terrain_label(kind)
      kind==:meadow ? p_('Sound RTS terrain','Meadows') : label(kind)
    end
    def sector_label(v)
      return _('Checking this sector.') if v[:visibility]==:loading
      return _('Unexplored') if v[:visibility] == :unknown
      if v[:visibility]==:remembered
        text=_('Last seen: %{terrain}') % {terrain:terrain_label(v[:terrain])}
        text+='. '+_('High ground') if v[:high]
        return text if @detail
        last=count_names(v[:last_contacts] || {})
        return last.empty? ? text : [text,_('Last known enemies: %{units}') % {units:last}].join('. ')
      end
      counts=v[:counts] || {}
      resources=Array(v[:deposits]).each_index.select { |i| v[:deposits][i].to_i.positive? }
      if @detail
        counts=Hash.new(0)
        resources=[]
        @seat.objects(@view.sector).each do |r|
          next unless (r[0]==0 || r[0]==1) && in_detail?(r[0]==0 ? r[4] : r[1])
          r[0]==0 ? counts[[r[2],r[3]]]+=1 : resources<<r[2]
        end
        @view.available.each do |r|
          counts[[@seat.number,r[1]]]+=1 if r[2]==@view.sector && in_detail?(@seat.owned_point(r[0]))
        end
      end
      sides=counts.group_by { |(owner,_),_| owner==@seat.number ? :own : (@seat.allied?(owner) ? :ally : :enemy) }
      parts=[terrain_label(v[:terrain])]
      parts<<_('High ground') if v[:high]
      parts<<(_('Enemies: %{units}') % {units:count_names(sides[:enemy])}) if sides[:enemy]
      parts<<(_('Allies: %{units}') % {units:count_names(sides[:ally])}) if sides[:ally]
      parts<<(_('Your units: %{units}') % {units:count_names(sides[:own])}) if sides[:own]
      names=[_('Gold'),_('Timber'),_('Stone')]
      resources.uniq.sort.each { |i| parts<<names[i] if names[i] }
      parts.join('. ')
    end
    def count_names(rows)
      totals=Hash.new(0)
      rows.each { |(_,kind),n| totals[kind]+=n }
      totals.sort_by { |k,_| Controls::TITLE_KEYS.fetch(k,[]) }.map do |kind,n|
        n==1 ? label(kind) : _('%{unit}: %{count}') % {unit:label(kind),count:n}
      end.join(', ')
    end
    def in_detail?(p)
      p && (!@detail || Terrain.offset(p).map { |v| (v*3).round.clamp(-1,1) }==@detail)
    end
    def speak_location
      seen=refresh_cell
      waiting=seen[:visibility]==:loading
      @terrain_when_ready=waiting ? @view.sector : nil
      @say.call([coordinate,(@detail && detail_name),(!waiting && sector_label(seen))].select { |part| part }.join('. '))
    end
    def sync_grid
      @grid.jump_to(@view.sector%@seat.width,@view.sector/@seat.width)
      refresh_cell
    end
    def location_view
      !@detail && @seat.respond_to?(:entry_survey) ? @seat.entry_survey(@view.sector) : @view.inspect_sector
    end
    def refresh_cell
      if @sounding_sector!=@view.sector
        @soundscape.change_sector if @sounding_sector && @soundscape.respond_to?(:change_sector)
        @sounding_sector=@view.sector
      end
      seen=location_view
      @terrain_when_ready=seen[:visibility]==:loading ? @view.sector : nil if @grid.arrow_move?
      label=seen[:visibility]==:loading ? '' : sector_label(seen)
      label=[detail_name,label].reject(&:empty?).join(', ') if @detail
      @grid.set_cell(@grid.x,@grid.y,label) unless @grid.cell_label==label
      seen
    end
    def describe_selection(details:false)
      rows = @view.selection
      return _('Nothing selected.') if rows.empty?
      by_kind=rows.group_by { |r| r[1] }
      groups = by_kind.map do |k,g|
        if rows.size==1
          _('%{unit} %{number}') % {unit:label(k),number:@view.number(g.first)}
        else
          name=group_label(k)
          by_kind.one? ? name : _('%{unit} %{count}') % {unit:name,count:g.size}
        end
      end
      sectors=rows.map { |r| r[2] }.uniq
      position = if sectors.size==1
        s=sectors.first
        @grid.coordinate_label(s % @seat.width,s / @seat.width)
      else
        _('Sectors: %{count}') % {count:sectors.size}
      end
      selected = if rows.size>1
        (n_('You control %{count} unit', 'You control %{count} units', rows.size) % {count:rows.size})+': '+groups.join(', ')
      else
        groups.join(', ')
      end
      words=[selected]
      words<<garrison_line(rows.first) if rows.one? && garrison_line(rows.first)
      words<<position
      if !details && rows.all? { |r| r[5]==rows.first[5] }
        activity=unit_activity(rows.first,rows.first[5])
        words<<activity if activity
      end
      if details && rows.size==1
        r=rows.first
        maximum=display_maximum_health(r).ceil
        words << (_('Health: %{current} of %{maximum}.') % {current:r[3],maximum:maximum}) if r[3]<maximum
      end
      if details && rows.size==1 && World::TROOPS.key?(rows.first[1])
        row=rows.first
        task=row[5]
        words << (unit_activity(row,task) || _('Idle'))
        if task && [:patrol,:move,:advance,:gather].include?(task.first) && task[1].is_a?(Integer)
          dest=task[1]
          words << @grid.coordinate_label(dest%@seat.width,dest/@seat.width)
          if [:move,:advance].include?(task.first) && task[3]
            dest=task[3]
            words << (_('Last waypoint: %{place}.') % {place:@grid.coordinate_label(dest%@seat.width,dest/@seat.width)})
          end
        end
      elsif details && rows.size==1 && (status=@seat.factory(rows.first[0]))
        recruits=recruitment_text(status[:recruitment],status[:training])
        words<<recruits if recruits
        words<<_('Upgrade in progress') if rows.first[5]&.first==:upgrade
        words << (_('Research: %{name}') % {name:label(status[:research])}) if status[:research]
        words<<fleet_activity([:paused_research,status[:paused_research]]) if status[:paused_research]
        words<<fleet_activity([:paused_upgrade,status[:paused_upgrade]]) if status[:paused_upgrade]
        if status[:blocked]
          reason = case status[:blocked]
          when :housing then _('Waiting for housing.')
          when :gold then _('Waiting for gold.')
          when :wood then _('Waiting for timber.')
          when :stone then _('Waiting for stone.')
          when :prerequisite then _('Waiting for the required building.')
          end
          words << reason if reason
        end
        if status[:repeat] && (status[:blocked] || status[:repeat] != status[:training])
          words << (_('Next: %{unit}.') % {unit:label(status[:repeat])})
        end
      end
      words.concat(fleet_details(rows)) if details
      words.map { |sentence| sentence.sub(/[.]\z/,'') }.join('. ')
    end
    # Prices belong to choosing an order, not to repeated activity reports.
    # Reuse the same map-specific plan as the costs/requirements reference.
    def order_label(choice)
      text=action_label(choice)
      op,kind,ids=choice
      return text unless %i[build train_once train research upgrade].include?(op)
      kind=kind.first if op==:build
      recipients=ids.to_h { |id| [id,true] }
      producers=@view.selection.select { |r| recipients[r[0]] }.map { |r| r[1] }.uniq
      plan=producers.lazy.flat_map { |producer| @seat.tree.plans(producer) }.
        find { |entry| entry[0]==(%i[build research upgrade].include?(op) ? op : :train) && entry[1]==kind }
      return text unless plan
      text=label(kind) if op==:train_once
      costs=plan_cost_details(plan,compact:true)
      costs=costs.each_with_index.map { |cost,i| i.zero? ? cost : cost[0].downcase+cost[1..] }
      costs.empty? ? text : [text,costs.join(', ')].join('. ')
    end
    def action_label(choice)
      return fleet_action_label(choice) if %i[pause_research resume_research pause_upgrade resume_upgrade cancel_refit refit deck_mode deck_crew deck_assign deck_cast].include?(choice.first)
      kind,target = choice
      case kind
      when :building_menu then p_('Sound RTS orders','Building')
      when :behavior_menu then _('Behavior')
      when :move then _('Move here')
      when :position then [_('Move to %{place}') % {place:@grid.coordinate_label(target[0]%@seat.width,target[0]/@seat.width)},plot_location(target[1])].reject(&:empty?).join(' ')
      when :tend then _('Work here: build, repair and gather')
      when :mode_offensive then _('Offensive stance')
      when :mode_defensive then _('Defensive stance')
      when :auto_gather then target ? _('Enable automatic gathering') : _('Disable automatic gathering')
      when :auto_repair then target ? _('Enable automatic repair') : _('Disable automatic repair')
      when :cancel_job
        case target
        when :construction then _('Cancel construction')
        when :upgrade then _('Cancel the upgrade')
        when :research then _('Cancel the last research project')
        end
      when :block then _('Block the passage to %{place}') % {place:@grid.coordinate_label(target[1]%@seat.width,target[1]/@seat.width)}
      when :hold then _('Hold position')
      when :focus_fire then _('Concentrate fire on: %{name}') % {name:target[2] ? own_label(target[2]) : label(target[1])}
      when :waypoint then _('Add this sector to the route')
      when :advance then _('Fight on the way here')
      when :patrol then _('Patrol to this sector and back')
      when :stop then _('Stop here')
      when :work then [_('Mine gold'),_('Gather timber'),_('Quarry stone')].fetch(target[1])
      when :build
        return _('Build: %{name}') % {name:label(target[0])} unless target[2] && %i[earthwork wall gate massive_wall massive_gate].include?(target[0])
        _('%{building}: %{direction}, towards %{place}') % {building:label(target[0]),direction:plot_location(edge_point(target[1],target[2])),place:@grid.coordinate_label(target[2]%@seat.width,target[2]/@seat.width)}
      when :resume_build then _('Help build: %{name}') % {name:own_label(target)}
      when :repair then _('Repair: %{name}') % {name:own_label(target)}
      when :repair_all then _('Repair all buildings')
      when :research then _('Research: %{name}') % {name:label(target)}
      when :upgrade then _('Upgrade to %{name}') % {name:label(target)}
      when :train_once then _('Train: %{name}') % {name:label(target)}
      when :train then _('Keep training: %{name}') % {name:label(target)}
      when :rally
        target.is_a?(Array) ? [_('Set the rally point here'),[_('Mine gold'),_('Gather timber'),_('Quarry stone')][target[1]]].join(': ') : _('Set the rally point here')
      when :stop_training then _('Stop automatic recruitment')
      when :cancel_training then _('Cancel the last recruit')
      when :cast then spell_order_label(target)
      when :unload_here then _('Disembark at the vehicle')
      when :unload then garrison_order?(choice) ? _('Dismiss the guard') : _('Disembark upon arrival %{place}') % {place:@grid.coordinate_label(target%@seat.width,target/@seat.width)}
      when :deliver then _('Deliver and return %{place}') % {place:@grid.coordinate_label(target%@seat.width,target/@seat.width)}
      when :load_all then garrison_order?(choice) ? _('Man the posts') : _('Pick up units here')
      when :load then (garrison_order?(choice) ? _('Man the post %{name}') : _('Pick up: %{name}')) % {name:own_label(target)}
      when :embark
        row=@seat.roster.find { |r| r[0]==target }
        text=row && World::BUILDINGS.key?(row[1]) ? _('Garrison %{name}') : _('Board: %{name}')
        text % {name:own_label(target)}
      end
    end
    def garrison_order?(choice)
      row=@seat.roster.find { |r| r[0]==choice[2]&.first }
      row && World::BUILDINGS.key?(row[1])
    end
    def own_label(id)
      if (row=@seat.roster.find { |r| r[0]==id })
        return _('%{unit} %{number}') % {unit:label(row[1]),number:@view.number(row)}
      end
      row=@seat.objects(@view.sector).find { |r| r[0]==0 && r[1]==id } if @seat.respond_to?(:objects)
      row ? [label(row[3]),row[7]].compact.join(' ') : _('That unit is no longer available.')
    end
    def problem(result)
      case result
      when :resources then _('Not enough gold or timber.')
      when :housing then _('Not enough housing.')
      when :route,:shore then _('There is no route to that sector.')
      when :route_full then _('The route already has eight waypoints.')
      when :queue_full then _('The order queue is full.')
      when :no_target then _('There is no suitable target here.')
      when :no_repairs then _('There are no damaged buildings within reach.')
      when :cooldown then _('That spell is not ready yet.')
      when :mana then _('Not enough mana.')
      when :site then _('There is no space to build here.')
      when :prerequisite then _('Another building is required first.')
      when :partial then _('Some units could no longer carry out that order.')
      when :upgrading then _('The selected unit is being upgraded.')
      when :passengers then _('There is no room for more passengers.')
      when :busy then _('Your previous orders are still being sent.')
      when :paused then _('The battle is paused.')
      else _('That order is no longer available.')
      end
    end
  end
end
