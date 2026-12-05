# frozen_string_literal: true
require_relative 'playfield'
module GameRoomRTS
  # Read-only map. It shares terrain, object browsing and native focus with
  # the player's field, but never exposes selection or command bindings.
  class SpectatorField < Playfield
    using GameRoomLocalization::Translations
    ALLOWED=%i[inspect next_object previous_object examine escape_map zoom battle_clock
      battle_menu hush_history louder quieter].freeze
    def dispatch(key,delayed:false)
      return choose_perspective if key==:perspective
      super if ALLOWED.include?(key)
    end
    def pan_steps(_dx,_dy,n); n; end
    def introduce
      return if @introduced
      @introduced=true
      @say.call([_('Observing the battle. Alt+F11 changes perspective.'),coordinate].join(' '))
    end

    private
    def bind_map_keys
      pairs={:b=>:inspect,:space=>:inspect,:enter=>:examine,:tab=>:next_object,
        [:tab,:shift]=>:previous_object,27=>:escape_map,121=>:battle_menu,
        [122,:option]=>:perspective,[:f3,:option]=>:battle_clock,:f8=>:zoom,
        :home=>:louder,:end=>:quieter}
      pairs.each { |key,action| @grid.bind_action(action,key:key) }
      [_('Arrows: explore one sector.'),_('B: Inspect this sector.'),
        _('Tab / Shift+Tab: Browse objects in this sector.'),
        _('Alt+F11: Choose the observer perspective.'),
        GameRoomContextHelp.shortcut_tip('Alt+M',_('Switch between the battle map and table controls')),
        GameRoomContextHelp.shortcut_tip('Alt+F3',_('Elapsed battle time')),
        GameRoomContextHelp.shortcut_tip('F7',_('Open the table chat')),
        GameRoomContextHelp.shortcut_tip('F11',_('Read the names of the players')),
        _('F10: Open the battle menu.')].each { |tip| @grid.add_tip(tip) }
    end
    def bind_battle_context
      @grid.bind_context(_('Battle map')) do |menu|
        menu.option(_('Inspect this sector')) { dispatch(:inspect) }
        menu.option(_('Observer perspective')) { dispatch(:perspective) }
      end
    end
    def choose_perspective
      labels=[_('Full map'),*(0...@seat.spectator_seats).map { |i| observer_name(i) }]
      choice=@choose.call(_('Observer perspective'),labels)
      return unless choice.is_a?(Integer) && choice.between?(0,labels.size-1)
      return unless @seat.set_spectator_perspective(choice.zero? ? nil : choice-1)
      clear_map_intent
      @soundscape&.quiet_ambient
      @soundscape&.change_sector
      refresh_cell
      @say.call(_('Perspective: %{name}') % {name:labels[choice]})
    end
    def observer_name(side)
      @participant_name&.call(side) || _('Neutral forces')
    end
    def sector_label(view)
      return super unless view[:visibility]==:visible
      text=[label(view[:terrain])]
      text<<_('High ground') if view[:high]
      counts=view[:counts] || {}
      if @detail
        counts=Hash.new(0)
        @seat.objects(@view.sector).each { |r| counts[[r[2],r[3]]]+=1 if r[0]==0 && in_detail?(r[4]) }
      end
      counts.group_by { |(owner,_),_| owner }.sort.each do |side,rows|
        text<<_('%{player}: %{units}') % {player:observer_name(side),units:count_names(rows)}
      end
      Array(view[:deposits]).each_with_index do |count,i|
        text<<[_('Gold'),_('Timber'),_('Stone')][i] if count.to_i.positive?
      end
      text.compact.join('. ')
    end
    def objects_here(useful:false)
      items=super
      objects=@seat.objects(@view.sector).select { |row| row[0]==0 }.to_h { |row| [row[1],row] }
      items.map do |id,words|
        row=objects[id[1]] if id.first==:entity
        [id,row ? [observer_name(row[2]),label(row[3]),row[7]].compact.join(' ') : words]
      end
    end
    def inspect_current_sector
      view=@view.inspect_sector
      if view[:visibility]==:loading
        @inspect_when_ready=@view.sector
        return
      end
      words=[coordinate,sector_label(view)]
      Array(view[:deposits]).each_with_index do |count,i|
        next unless count.to_i.positive?
        words<<([_('Gold deposit: %{count}.'),_('Timber: %{count}.'),_('Stone: %{count}.')][i] % {count:count})
      end
      @say.call(words.join('. '))
    end
  end
end
