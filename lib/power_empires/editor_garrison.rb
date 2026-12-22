# frozen_string_literal: true
require_relative '../game_room_localization'

module GameRoomPowerEmpires
  module EditorGarrison
    using GameRoomLocalization::Translations
    private

    def army_owners
      owners=(1..@project.players.size).to_a+Array.new(@project.data['neutrals']) { |i| -i }
      if !@project.mission? && owners.last>-47 && @project.cells.any? { |c| c['army'].any? { |r| r[0]==owners.last } }
        owners << owners.last-1
      end
      owners
    end

    def post_description(row)
      kind=row[1].to_sym
      return unless World::BUILDINGS.key?(kind) && (capacity=World::TRANSPORT[kind])
      text=_('Posts: %{count} of %{capacity}') % {count:@project.used_posts(row),capacity:capacity*row[2]}
      groups=@project.garrison(row).map { |type,n,_| "#{label(type.to_sym)} #{n}" }
      ([text]+groups).join(', ')
    end

    def army_label(row)
      owner,kind,n,hp,to=row
      text="#{owner_label(owner)}, #{label(kind.to_sym)} #{n}"
      text+=", "+(_('Passage to %{place}') % {place:@project.coordinate(to)}) if to
      posts=post_description(row)
      text+=", "+posts if posts
      text+=", #{hp}%" unless hp==100
      text
    end

    def building_ordinal(row)
      return 1 if row[2]==1
      ask([[_('Building number in this group'),1,1..row[2]]])&.first
    end

    def edit_selected_building
      entry=objects[@object] if @object && !@selection
      row=cell['army'][entry.army_index] if entry&.army_index
      return edit_sector unless row && World::BUILDINGS.key?(row[1].to_sym)
      actions={}
      if post_description(row)
        actions[:move]=_('Move from sector')
        actions[:add]=_('Add to garrison')
        actions[:release]=_('Return to sector') unless @project.garrison(row).empty?
      end
      actions[:owner]=_('Owner: %{owner}') % {owner:owner_label(row[0])}
      actions[:settings]=_('Building settings')
      actions[:sector]=_('Edit sector')
      index=choose(entry.text,actions.values)
      return unless index
      action=actions.keys[index]
      return edit_sector if action==:sector
      return edit_army(entry.army_index) if action==:settings
      ordinal=building_ordinal(row)
      return unless ordinal
      case action
      when :owner
        owners=army_owners
        i=choose(_('Owner'),owners.map { |o| owner_label(o) },owners.index(row[0]))
        return unless i && owners[i]!=row[0]
        change do
          row=@project.single_building(at,row,ordinal)
          row[0]=owners[i]
          @project.data['neutrals']=[@project.data['neutrals'],1-row[0]].max
        end
      when :release
        groups=@project.garrison(row)
        pos=choose(actions[action],groups.map { |k,n,hp| "#{label(k.to_sym)} #{n}, #{hp}%" })
        return unless pos
        max=groups[pos][1]
        answer=ask([[_('Count'),max,1..max]])
        return unless answer
        change { @project.release_posts(at,row,pos,answer.first) }
      else
        row=staff_building(row,ordinal,action,actions[action])
        return unless row
      end
      # Keep the same fort selected even when the transferred group had
      # an earlier index and disappeared from the list.
      current=cell['army'].index { |r| r.equal?(row) }
      @object=objects.index { |r| r.army_index==current }
      @notice=army_label(row)
    end

    def staff_building(row,ordinal,action,title)
      fort=row[1].to_sym
      free=World::TRANSPORT.fetch(fort)-@project.used_posts(row)
      if free.zero?
        @notice=_('%{name}: all posts are already occupied.') % {name:label(fort)}
        return
      end
      kinds=@project.garrison_kinds(fort).select { |k| MagicRules.passenger_volume(fort,k)<=free }
      source=nil
      if action==:move
        groups=cell['army'].select { |r| r[0]==row[0] && kinds.include?(r[1].to_sym) }
        if groups.empty?
          @notice=_('No eligible units of this owner in the sector.')
          return
        end
        i=choose(title,groups.map { |group| army_label(group) })
        return unless i
        source=groups[i]
        kind=source[1].to_sym
      else
        i=choose(title,kinds.map { |k| label(k) })
        return unless i
        kind=kinds[i]
      end
      max=free/MagicRules.passenger_volume(fort,kind)
      max=[max,source[2]].min if source
      specs=[[_('Count, up to %{number}') % {number:max},source ? max : 1,1..max]]
      specs << [_('Health (given as a percentage)'),100,1..100] unless source
      answer=ask(specs)
      return unless answer
      change { row=@project.post_units(at,row,ordinal,kind,answer[0],answer[1],source:source) }
      row
    end
  end
end
