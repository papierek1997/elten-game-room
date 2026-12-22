# frozen_string_literal: true
require_relative '../game_room_localization'

module GameRoomPowerEmpires
  module KeyboardCommands
    using GameRoomLocalization::Translations
    TARGETLESS=%i[train_once train stop_training cancel_training research upgrade repair_all hold fold_wings spread_wings surface submerge stop cancel_job auto_gather auto_repair mode_offensive mode_defensive pause_research resume_research pause_upgrade resume_upgrade refit cancel_refit deck_mode deck_crew deck_assign unload_here].freeze
    # Original style.txt letters after translating upstream unit identifiers.
    ORDER_LETTERS={farm:'f',mill:'l',barracks:'b',hall:'h',forge:'k',stables:'s',workshop:'w',
      lair:'d',tower:'m',temple:'p',crypt:'n',watchpost:'t',earthwork:'a',wall:'a',gate:'g',worker:'p',
      infantry:'f',archer:'a',dark_archer:'d',rider:'k',catapult:'c',dragon:'d',mage:'m',
      priest:'p',necromancer:'n',air_transport:'f',gunship:'f',teleportation:'t',recall:'r',
      conversion:'c',summon_dragon:'d',blight:'f',raise_dead:'r',resurrection:'r',storm:'m',
      exorcism:'e',vision:'v',patrol:'p',repair_all:'r'}.freeze

    def escape_context?; !!(@fortifications_pending || @chosen_order || @mnemonics || @pending_menu || @immersed || @detail || @target || @pending_object); end
    def reviewing_alert?; !!@history_read; end
    def turn_listener(dx,_dy)
      return false unless @immersed
      unless dx.zero? || @view.selection.empty?
        @bearing=(@bearing+dx)%8
        @soundscape.heading=@bearing if @soundscape
        @say.call([_('North'),_('Northeast'),_('East'),_('Southeast'),_('South'),_('Southwest'),_('West'),_('Northwest')][@bearing])
      end
      true
    end

    # A hidden tile must not become a source of live map intelligence.
    # Peeking ahead never changes the remote seat's network subscription.
    def pan_steps(dx,dy,n,free_navigation:false)
      x,y=@view.sector%@seat.width,@view.sector/@seat.width
      view=@seat.respond_to?(:navigation_survey) ? @seat.navigation_survey(@view.sector) : @view.inspect_sector
      fly=@view.selection.any? { |r| World::TROOPS[r[1]]&.last==:air && !@view.grounded_dragon?(r[1],r[0]) }
      spell=@chosen_order[0]==:cast && Development::ABILITY[@chosen_order[1][0]] if @chosen_order
      range=@seat.tree.property(spell,'effect_range',0) if spell && !Development::SELF_SPELLS.include?(@chosen_order[1][0])
      free=free_navigation || practice_view? || fly || range=='inf' || range.to_f>12
      @crossing_earthwork=false
      crossed=nil
      n.times do |i|
        ax,ay=(x+dx)%@seat.width,(y+dy)%@seat.height
        beyond=!(x+dx).between?(0,@seat.width-1) || !(y+dy).between?(0,@seat.height-1)
        if ax==x && ay==y || beyond && !Array(view[:wrap_exits]).include?(ay*@seat.width+ax)
          @soundscape&.signal(:blocked)
          @say.call(_('Edge of the map.'))
          return i
        end
        # Geography is remembered permanently. A wall seen in an old visit
        # is not proof that the same movable obstruction still exists.
        exit_to=view[:exits]&.find { |dest,_,open| dest==ay*@seat.width+ax &&
          (beyond || !Array(view[:wrap_only_exits]).include?(dest)) &&
            (open || view[:visibility]==:remembered && !Array(view[:fresh_exits]).include?(dest)) }
        if !free && %i[visible remembered].include?(view[:visibility]) && view[:exits] && !exit_to &&
            !Array(view[:water_edges]).include?(ay*@seat.width+ax)
          @soundscape&.signal(:blocked)
          place=@grid.coordinate_label(ax,ay)
          known_exit=Array(view[:exits]).any? { |dest,_,_| dest==ay*@seat.width+ax &&
            (beyond || !Array(view[:wrap_only_exits]).include?(dest)) }
          @say.call((known_exit ? _('Passage to %{place} is blocked.') : _('No land passage to %{place}.')) % {place:place})
          return i
        end
        crossed=exit_to[1]==:bridge ? :bridge : :passage if exit_to
        if exit_to && !%i[portal teleport].include?(exit_to[1]) && own_earthwork?(y*@seat.width+x,ay*@seat.width+ax,dx,dy)
          @crossing_earthwork=true
        end
        x,y=ax,ay
        view=if i+1<n && @seat.respond_to?(:navigation_survey)
          @seat.navigation_survey(y*@seat.width+x)
        elsif i+1<n && !@seat.respond_to?(:awaiting?)
          @seat.survey(y*@seat.width+x)
        else
          {}
        end
      end
      @crossing_sound=crossed
      n
    end

    def mnemonic_pending?; !!@mnemonics; end
    def mnemonic_letter(key)
      entries=@mnemonics
      @mnemonics=nil
      signatures=entries && entries[key]
      choices=signatures && @view.actions.select { |c| signatures.any? { |s| picked_order?(c,s) } }
      return @say.call(_('No matching order.')) if !choices || choices.empty?
      n=choices.size==1 ? 0 : @choose.call(_('Orders'),choices.map { |c| order_label(c) })
      return unless n.is_a?(Integer) && n.between?(0,choices.size-1)
      @chosen_order=order_signature(choices[n])
      return browse_orders(:validate,true) if targetless_order?(choices[n])
      @say.call(order_label(choices[n]))
    end

    private
    def targetless_order?(choice)
      TARGETLESS.include?(choice[0]) || choice[0]==:cast && Development::SELF_SPELLS.include?(choice[1].first)
    end
    def keyboard_command(key)
      case key
      when :pick_mnemonic
        @mnemonics=nil
        by=Hash.new { |h,k| h[k]=[] }
        words=@view.actions.filter_map do |c|
          # A spell has its own letter; researching that spell does not.
          kind=%i[build cast].include?(c[0]) ? c[1].first : (%i[train_once upgrade].include?(c.first) ? c[1] : c[0])
          letter=ORDER_LETTERS[kind]
          next unless letter
          by[letter]<<order_signature(c)
          "#{letter.upcase}: #{order_label(c)}"
        end
        @mnemonics=by unless words.empty?
        @say.call(words.empty? ? _('No matching order.') : words.join('. '))
      when :command_object
        id=@target && @target[0]==@view.sector && @target[1]
        row=id && id.first==:own && @view.available.find { |r| r[0]==id[1] && r[2]==@view.sector }
        finish_selection(row && @view.directory_select([row[0]]))
      when :examine
        item=@target && @target[0]==@view.sector && objects_here.find { |id,_| id==@target[1] }
        item ? @say.call(item.last) : speak_location
      when :hush_history
        @grid.__send__(:speech_stop) if @history_read
        @history_read=false
      when :escape_map
        if @fortifications_pending
          @fortifications_pending=false
          @say.call(_('Nothing selected.'))
        elsif @mnemonics || @chosen_order || @pending_menu
          @chosen_order=@mnemonics=@pending_menu=nil
          @say.call(_('Order cancelled.'))
        elsif @immersed
          stop_follow
          @say.call(_('Battle map'))
        elsif @detail
          dispatch(:zoom)
        elsif @target || @pending_object
          clear_map_intent
          @say.call(coordinate)
        end
      when :immersion
        return if @immersed # Original Ctrl+Space enters; Escape leaves.
        row=@view.selection.first
        @following,@immersed,@bearing=row&.first,true,0
        @soundscape.immersed=true if @soundscape.respond_to?(:immersed=)
        @detail=nil
        row && !choosing_destination? ? locate_row(row) : update_detail
        @soundscape.heading=0 if @soundscape
        @say.call(row ? _('Following %{unit}.') % {unit:unit_line(row)} : _('First-person view.'))
      when :battle_clock
        m,s=(@seat.summary[:tick].to_i / 4).divmod(60)
        @say.call(_('Battle time: %{minutes}:%{seconds}.') % {minutes:m,seconds:s.to_s.rjust(2,'0')})
      when :toggle_bell
        @bell=!@bell; @bell_minute=@seat.summary[:tick].to_i/240
        @say.call(@bell ? _('Minute bell on.') : _('Minute bell off.'))
      when :toggle_tick
        @audible_ticks=!@audible_ticks; @sound_tick=nil
        @say.call(@audible_ticks ? _('Audible ticks on.') : _('Audible ticks off.'))
      when :louder,:quieter
        @battle_volume=((@battle_volume || 100)+(key==:louder ? 10 : -10)).clamp(0,100)
        @soundscape.volume=@battle_volume if @soundscape
        @say.call(_('Battlefield volume: %{value}%%.') % {value:@battle_volume})
      when :battle_menu
        menu=Menu.new(_('Battle map'),:menu)
        @grid.context(menu,false)
        menu.open
      end
    end
  end
end
