# frozen_string_literal: true
require_relative '../game_room_localization'

module GameRoomPowerEmpires
  module EditorActions
    using GameRoomLocalization::Translations
    private
    def perform(action)
      if action==:menu
        actions={explore:_('Exploration'),check:_('Check map'),test:_('Test map'),stock:_('Starting resources'),
          mark:_('Select area'),undo:_('Undo'),redo:_('Redo'),save:_('Save project'),help:_('Help')}
        actions=actions.slice(:explore,:help) if @explorer
        index=choose(@project.data['name'],actions.values)
        action=index && actions.keys[index]
      end
      return unless action
      if @explorer && ![:explore,:help].include?(action)
        @notice=_('Leave exploration to edit the map.')
        return
      end
      case action
      when :sector then edit_selected_building
      when :remove_object then remove_selected_object
      when :explore then toggle_exploration
      when :stock then starting_resources
      when :test then test_project
      when :check then check_project
      when :help
        message(_('Arrows move. Enter edits the sector. Tab and Shift+Tab review objects. V reads the selected meadow position from the sector centre. Delete removes the selected meadow or the whole selected group of units or buildings. B reads the sector. M opens the project menu. Space marks the first and last corners, then clears the selection. Ctrl+Z undoes a change, Ctrl+Y redoes it. Changes are saved automatically. Ctrl+S saves again. The grave key toggles exploration. T tests a copy. Escape asks before leaving the editor.'))
      when :save then @notice=_('Project saved.') if save
      when :mark
        if @selection
          @selection=nil
          @notice=_('Selection cleared.')
        elsif @mark
          @selection=@project.area(@mark,at)
          @notice=_('Selected sectors: %{count}') % {count:@selection.size}
          @mark=nil
        else
          @mark=at
          @notice=_('First corner. Move to the opposite corner and press Space.')
        end
      when :undo,:redo
        if @project.restore(action==:redo)
          @object=@next_object=nil
          @notice=action==:undo ? _('Change undone.') : _('Change restored.')
          save
        else
          @notice=_('No changes available.')
        end
      end
    end

    def remove_selected_object
      index=@object
      rows=objects
      entry=index && rows[index]
      if entry&.army_index
        change { remove_army_row(entry.army_index) }
        @notice=_('Removed: %{item}') % {item:entry.text}
      elsif (number=selected_meadow(rows))
        change { @project.delete_meadow(at,number) }
        @notice=_('Meadow %{number} removed.') % {number:number}
      else
        @notice=_('Select a meadow, unit group or building with Tab.')
        return
      end
      @next_object=index
    end

    def change(&block)
      return unless @project.change(&block)
      @object=@next_object=nil
      @notice=_('Selected sectors: %{count}') % {count:@selection.size} if @selection
      save
    end

    def sector_value(key,s)
      c=@project.cells.fetch(s)
      case key
      when :terrain then terrain_label(c['type'].to_sym)
      when :high then c['high'] ? _('Yes') : _('No')
      when :flight then (c['mask']&4).zero? ? _('Yes') : _('No')
      when :plots then c['plots']
      when :nodes
        return _('None') if c['nodes'].empty?
        names=resources
        totals=Array.new(names.size,0)
        c['nodes'].each { |k,n| totals[k]+=n }
        totals.each_index.filter_map { |k| "#{names[k]} #{totals[k]}" if totals[k]>0 }.join(', ')
      when :army then c['army'].sum { |row| row[2]+@project.garrison(row).sum { |g| g[1] } }
      when :start
        owners=@project.players.each_index.select { |i| @project.players[i]['start']==s }
        owners.empty? ? _('None') : owners.map { |i| owner_label(i+1) }.join(', ')
      when :claims
        armies=@project.entry_claims.select { |_,place| place==s }
        armies.empty? ? _('None') : armies.map { |owner,_| owner_label(owner) }.join(', ')
      when :goal then @project.data['goal']==s ? _('Yes') : _('No')
      when :passages
        paths=@project.passages(s).each_with_index.filter_map do |kind,i|
          next unless kind
          directions[i]+(kind=='bridge' ? " #{label(:bridge)}" : '')
        end
        paths.empty? ? _('None') : paths.join(', ')
      end
    end

    def sector_options(actions)
      sectors=area
      actions.map do |key,name|
        next name if key==:clear
        value=sector_value(key,sectors.first)
        value=_('Different values') if sectors.any? { |s| s!=sectors.first && sector_value(key,s)!=value }
        "#{name}: #{value}"
      end
    end

    def edit_sector
      actions={terrain:_('Terrain'),passages:_('Land passages'),plots:_('Meadows'),
        nodes:_('Resource deposits'),army:_('Units and buildings'),start:_('Starting sector'),
        high:_('High ground'),flight:_('No flights')}
      actions.delete(:passages) if (cell['mask']&1).zero?
      unless area.all? { |s| @project.supports_plots?(s) }
        actions.delete(:plots)
        actions.delete(:nodes) if @selection || cell['nodes'].empty?
      end
      actions.delete(:army) if cell['army'].empty? && (cell['mask']&7).zero?
      actions[:goal]=_('Destination') if @project.mission?
      unless @project.mission?
        if @project.entry_claims.any? || @project.cells.any? { |c| c['army'].any? { |row| row[0]<=0 } }
          actions[:claims]=_('Claim neutral armies')
        end
      end
      if @selection
        actions=actions.slice(:terrain,:plots,:nodes,:high,:flight)
        actions[:clear]=_('Clear selection')
      end
      header=@selection ? _('Selected sectors: %{count}') % {count:@selection.size} : @grid.coordinate_label
      i=choose(header,sector_options(actions))
      return unless i
      case actions.keys[i]
      when :clear then perform(:mark)
      when :terrain
        types=Terrain::TYPES
        n=choose(_('Terrain'),types.map { |t| terrain_label(t) },types.index(cell['type'].to_sym))
        return unless n
        change { area.each { |s| @project.set_terrain(s,types[n].to_s) } }
        if area.any? { |s| !@project.supports_plots?(s) && @project.cells[s]['nodes'].any? }
          @notice=_('Deposits are not allowed on this terrain.')
        end
      when :high,:flight
        high=actions.keys[i]==:high
        current=high ? cell['high'] : (cell['mask']&4).zero?
        n=choose(actions.values[i],[_('No'),_('Yes')],current ? 1 : 0)
        return unless n
        change do
          area.each do |s|
            c=@project.cells[s]
            if high
              c['high']=n==1
            elsif c['type']!='cave'
              c['mask']=n==1 ? c['mask']&3 : c['mask']|4
            end
          end
        end
        @notice=_('Aircraft cannot enter caves.') if !high && n==0 && area.any? { |s| @project.cells[s]['type']=='cave' }
      when :plots
        v=ask([[_('Meadows per sector'),cell['plots'],0..64]])
        change { area.each { |s| @project.set_meadow_count(s,v[0]) } } if v
      when :passages then edit_passages
      when :nodes then edit_deposits
      when :army then edit_army
      when :claims then edit_claims
      when :start then edit_start
      when :goal then change { @project.data['goal']=at }
      end
    end

    def edit_passages
      options=[_('Closed'),_('Path'),label(:bridge)]
      states=[nil,'path','bridge']
      keys=[]
      fields=[]
      @project.edges(at).each_with_index do |(origin,key,dest,wrap),i|
        row=@project.cells[origin]
        next if wrap && !row[key]
        next if (cell['mask'] & @project.cells[dest]['mask'] & 1).zero?
        keys<<[origin,key]
        fields<<["#{directions[i]} #{@project.coordinate(dest)}",states.index(row[key]),options]
      end
      return message(_('No land passages')) if fields.empty?
      v=ask(fields)
      return unless v
      change { keys.each_with_index { |(s,key),i| @project.cells[s][key]=states[v[i]] } }
    end

    def edit_deposits
      nodes=cell['nodes']
      # A selection may lie away from the cursor and mix kinds of terrain.
      usable=area.select { |s| @project.supports_plots?(s) }
      if usable.empty?
        change { area.each { |s| @project.remove_deposits(s) } } if choose(_('Remove all deposits?'),[_('No'),_('Yes')])==1
        return
      end
      rows=[_('Add deposit')]
      rows.concat(nodes.map { |k,n| "#{resources[k]} #{n}" }) unless @selection
      rows<<_('Remove all deposits')
      i=choose(_('Resource deposits'),rows)
      return unless i
      if i==rows.size-1
        change { area.each { |s| @project.remove_deposits(s) } } if confirm(_('Remove all deposits?').dup)
        return
      end
      type,q=i.zero? ? [0,100] : nodes.fetch(i-1)
      v=ask([[_('Resource'),type,resources],[_('Amount (zero removes this deposit)'),q,0..999999]])
      return unless v
      change do
        if i.zero?
          usable.each { |s| @project.add_deposit(s,v) } if v.last>0
        elsif v.last.zero?
          @project.remove_deposits(at,i-1,1)
        else
          nodes[i-1]=v
        end
      end
    end

    def edit_start
      i=choose(_('Starting sector'),@project.players.each_with_index.map do |p,j|
        [owner_label(j+1),p['start'] && @project.coordinate(p['start'])].compact.join(', ')
      end)
      return unless i
      choices={base:_('Start with town hall and three workers'),custom:_('Use only placed units and buildings'),remove:_('Remove start')}
      choices.delete(:base) unless @project.allows_kind?(at,:hall)
      which=choose(owner_label(i+1),choices.values)
      return unless which
      selected=choices.keys[which]
      change { @project.start_here(i+1,selected==:remove ? nil : at,selected==:base) }
    end

    def starting_resources
      i=choose(_('Starting resources'),@project.players.each_index.map { |j| owner_label(j+1) })
      return unless i
      p=@project.players[i]
      v=ask(resources.each_with_index.map { |title,j| [title,p['stock'][j],0..999999] })
      change { p['stock']=[v[0],v[1],v[2]||0] } if v
    end

    def remove_army_row(index)
      row=cell['army'].delete_at(index)
      @project.garrison(row).each { |kind,n,hp| cell['army'] << [row.first,kind,n,hp] }
    end

    def edit_army(row_index=nil)
      rows=cell['army']
      troops=@project.available_kinds.select { |kind| @project.allows_kind?(at,kind) }
      buildings=MapProject::STRUCTURES.select { |kind| @project.allows_kind?(at,kind) }
      options={}
      options[:troops]=_('Add units') unless troops.empty?
      options[:buildings]=_('Add building') unless buildings.empty?
      unless row_index
        index=choose(_('Units and buildings'),options.values+rows.map { |r| army_label(r) })
        return unless index
        row_index=index-options.size
      end
      existing=row_index>=0 && rows[row_index]
      owner,k,n,hp=existing || [1,nil,1,100]
      building=existing ? World::BUILDINGS.key?(k.to_sym) : options.keys[index]==:buildings
      kinds=building ? buildings : troops
      # Incompatible survivors of a terrain change can still be removed
      # with count zero, or replaced by a compatible type.
      kinds.unshift(k.to_sym) if existing && !kinds.include?(k.to_sym)
      if building && @project.barrier_choices(at,except:existing).empty?
        kinds.reject! { |kind| MapProject::BARRIERS.include?(kind.to_s) && kind.to_s!=k }
      end
      owners=army_owners
      # Put the prompt on the list itself so focus announces the current
      # unit in the same utterance, including for the initial selection.
      heading=building || existing ? _('Type') : _('Choose what to add')
      fields={
        type:[heading,k ? kinds.index(k.to_sym) : 0,kinds.map { |kind| label(kind) }],
        count:[_('Count (zero removes the group)'),n,0..MapProject::MAX_UNITS],
        health:[_('Health (given as a percentage)'),hp,1..100],
        owner:[_('Owner'),owners.index(owner),owners.map { |o| owner_label(o) }]
      }
      order=building ? [:owner,:type,:count,:health] : [:type,:count,:health,:owner]
      values=ask(fields.values_at(*order))
      return unless values
      v=order.zip(values).to_h
      kind=kinds[v[:type]].to_s
      return message(_('Incompatible terrain.')) if v[:count]>0 && !@project.allows_kind?(at,kind.to_sym)
      row=[owners[v[:owner]],kind,v[:count],v[:health]]
      if v[:count]>0 && MapProject::BARRIERS.include?(kind)
        exits=@project.barrier_choices(at,except:existing)
        return message(_('No land passages')) if exits.empty?
        pos=choose(label(kind.to_sym),exits.map { |dest| _('Passage to %{place}') % {place:@project.coordinate(dest)} },
          existing ? exits.index(existing[4]) || 0 : 0)
        return unless pos
        return message(_('This change exceeds the map limits.')) if v[:count]!=1
        row<<exits[pos]
      end
      if existing && existing[5] && !existing[5].empty? && v[:count]>0
        if v[:count]!=1 || kind!=existing[1]
          return message(_('Keep the type and count of a staffed or marked building.'))
        end
        row[5]=existing[5]
      end
      change do
        if v[:count].zero?
          remove_army_row(row_index) if existing
        else
          @project.data['neutrals']=[@project.data['neutrals'],1-row.first].max
          rows[existing ? row_index : rows.size]=row
        end
      end
    end

    def show_route_warnings(warnings)
      return if warnings.empty?
      resources=[_('Gold'),_('Wood'),_('Stone')]
      rows=warnings.map do |kind,s,owner,value|
        detail=case kind
        when :isolated then _('No open land route to another starting sector.')
        when :resource then _('No open land route to a deposit of this resource.')+' '+resources.fetch(value)
        when :no_settlement then _('No building that keeps this player in the game. The player loses as soon as the battle starts.')
        when :goal_reached then _('The destination is already occupied. The mission is won as soon as it starts.')
        when :closed_goal then _('No land route from the start to the destination.')
        when :closed_claim then _('No player has an open land route to this claim sector.')
        when :unequal
          distances=value.each_with_index.map { |steps,i| "#{owner_label(i+1)} #{steps || _('No route')}" }
          [_('Unequal distances to the claim sector in land crossings.'),*distances].join('. ')
        end
        [@project.coordinate(s),owner_label(owner),detail].join('. ')
      end
      index=choose(_('Map warnings. Enter goes to the sector. Testing is still possible.'),rows)
      @notice=nil
      if index
        s=warnings[index][1]
        @grid.jump_to(s%@project.width,s/@project.width)
        @object=@next_object=nil
        @notice=rows[index]
      end
    end

    def check_project(count=@project.players.size,testing:false)
      problems=@project.issues(count)
      if problems.empty?
        @notice=_('No errors found.')
        show_route_warnings(@project.route_warnings(count)) unless testing
        return true
      end
      text={missing:_('Missing starting sector.'),empty:_('No starting units or buildings.'),
            taken:_('Starting sector already taken.'),terrain:_('Incompatible terrain.'),goal:_('Choose a destination.'),
            empty_army:_('Add units to this army or disable its claim rule.'),
            claim_target:_('Choose a target building belonging to this neutral army.'),
            claim_count:_('The army has too few units or buildings for this condition.'),
            deposit:_('Deposits are not allowed on this terrain.')}
      index=choose(_('Check map'),problems.map do |kind,s,owner,type|
        [s && @project.coordinate(s),owner && owner_label(owner),type && label(type),text.fetch(kind)].compact.join('. ')
      end)
      if index && (s=problems[index][1])
        @grid.jump_to(s%@project.width,s/@project.width)
        @object=@next_object=nil
      end
      false
    end

    # A group is checked only when all its members are selected. Reflecting
    # a manual exception in the group list must not clear its other members.
    def exploration_name(kind)
      kind==:walking_dragon ? [label(:dragon),_('Wings folded')].join(', ') : label(kind)
    end

    def expedition_lists(kinds)
      headings={land:_('Ground units'),water:_('Water units'),air:_('Flying units')}
      members=kinds.each_index.group_by { |i| ProjectExplorer.medium(kinds[i]) }
      rows=headings.keys.map { |medium| members.fetch(medium) }
      groups=ListBox.new(headings.values,header:_('Exploration. Space selects groups. Tab goes to individual units.'),
        flags:ListBox::Flags::MultiSelection,quiet:true)
      list=ListBox.new(kinds.map { |k| exploration_name(k) },header:_('Unit types'),
        flags:ListBox::Flags::MultiSelection,quiet:true)
      reflecting=false
      groups.on(:multiselection_selected) do |index|
        list.select_multiselection_indices(rows.fetch(Array(index).first)) unless reflecting
      end
      groups.on(:multiselection_unselected) do |index|
        list.deselect_multiselection_indices(rows.fetch(Array(index).first)) unless reflecting
      end
      list.on(:multiselection_changed) do
        selected=list.multiselections
        full,partial=rows.each_index.partition { |i| (rows[i]-selected).empty? }
        reflecting=true
        begin
          groups.select_multiselection_indices(full)
          groups.deselect_multiselection_indices(partial)
        ensure
          reflecting=false
        end
      end
      [groups,list]
    end

    def expedition
      kinds=ProjectExplorer.profiles(@project)
      groups,list=expedition_lists(kinds)
      clear=Button.new(_('Deselect all'))
      side=ListBox.new(@project.players.each_index.map { |j| owner_label(j+1) },header:_('Player'),quiet:true)
      ok,cancel=Button.new(_('Explore')),Button.new(_('Cancel'))
      form=GameRoomUI::Form.new([groups,list,clear,side,ok,cancel],program:@program,quiet:true)
      form.close_unless(&@valid)
      form.accept_button,form.cancel_button=ok,cancel
      result=nil
      clear.on(:press) do
        list.deselect_multiselection_indices(list.multiselections)
        speak(_('Selection cleared.'))
      end
      ok.on(:press) do
        ids=list.multiselections
        if ids.empty?
          speak(_('Select at least one unit.'))
          next
        end
        result=ProjectExplorer.new(@project,ids.map { |i| kinds.fetch(i) },seat:side.index)
        form.resume
      end
      cancel.on(:press) { form.resume }
      form.wait
      result
    end

    def toggle_exploration
      if @explorer
        @grid.try_step=@explorer=nil
        @notice=_('Map design')
        return
      end
      candidate=expedition
      return unless candidate
      if (kind=candidate.excluded(at))
        @notice=_('%{unit} cannot start here.') % {unit:exploration_name(kind)}
        return
      end
      @explorer=candidate
      @notice=candidate.kinds.map { |k| exploration_name(k) }.join(', ')
      @grid.try_step=method(:explore_step)
    end

    def explore_step(dx,dy)
      direction=dx==1 ? 1 : dx==-1 ? 3 : dy==-1 ? 0 : 2
      dest,problem,unit=@explorer.step(at,direction)
      return [dest%@project.width,dest/@project.width] if dest
      place=@project.coordinate(@project.edges(at)[direction][2])
      text=case problem
        when :edge then _('Edge of the map.')
        when :forest,:barrier then _('Passage to %{place} is blocked.') % {place:place}
        when :terrain
          case ProjectExplorer.medium(unit)
          when :air then _('No flight path to %{place}.') % {place:place}
          when :water then _('No water route to %{place}.') % {place:place}
          else _('No land passage to %{place}.') % {place:place}
          end
        else _('No land passage to %{place}.') % {place:place}
      end
      speak(text)
      nil
    end
  end
end
