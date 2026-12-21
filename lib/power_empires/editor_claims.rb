# frozen_string_literal: true
require_relative '../game_room_localization'

module GameRoomPowerEmpires
  module EditorClaims
    using GameRoomLocalization::Translations
    private

    def claim_types(s)
      {entry:_('First unit to enter %{place}') % {place:@project.coordinate(s)},
       power:_('Gain a combat advantage'),troops:_('Defeat or convert troops'),
       buildings:_('Destroy buildings'),building:_('Destroy a specific building'),
       hold:_('Hold the sector'),off:_('Off')}
    end

    def target_name(s,row,i)
      parts=[@project.coordinate(s),label(row[1].to_sym)]
      parts<<(_('Passage to %{place}') % {place:@project.coordinate(row[4])}) if row[4]
      parts << "#{row[3]}%" if row[3]<100
      parts << (_('Group of %{count}') % {count:row[2]}) if row[2]>1
      "#{i+1}. "+parts.join(', ')
    end

    def claim_condition(owner,s,mode=nil,value=nil)
      return _('On entering %{place}') % {place:@project.coordinate(s)} unless mode
      names=claim_types(s)
      key=mode.split('_').first.to_sym
      detail=case mode
      when 'hold' then _('%{seconds} seconds of game time') % {seconds:value}
      when 'building'
        targets=@project.claim_targets(owner)
        i=targets.index { |_,r| r.dig(5,'key')==value }
        i ? target_name(*targets[i],i) : _('Choose a target building belonging to this neutral army.')
      when 'power','troops_percent','buildings_percent' then "#{value}%"
      else value.to_s
      end
      [@project.coordinate(s),names.fetch(key),detail].join(', ')
    end

    def edit_claims
      rules=@project.entry_claims.to_h { |owner,s,*rule| [owner,[s,*rule]] }
      totals=Hash.new(0)
      @project.cells.each do |c|
        c['army'].each { |r| totals[r.first]+=r[2]+@project.garrison(r).sum { |g| g[1] } if r.first<=0 }
      end
      owners=(totals.keys | rules.keys).sort.reverse
      labels=owners.map do |owner|
        state=rules.key?(owner) ? claim_condition(owner,*rules[owner]) : _('Off')
        "#{owner_label(owner)}. #{_('Units and buildings')}: #{totals[owner]}. #{state}"
      end
      i=choose(_('Claim neutral armies'),labels)
      return unless i
      owner=owners.fetch(i)
      names=claim_types(at)
      choice=choose(owner_label(owner),names.values)
      return unless choice
      type=names.keys.fetch(choice)
      _,prior,previous=rules[owner]
      case type
      when :entry,:off
        change { @project.claim_on_entry(owner,type==:entry ? at : nil) }
      when :building
        targets=@project.claim_targets(owner)
        if targets.empty?
          @notice=_('This army has no buildings.')
          return
        end
        pos=choose(names[type],targets.each_with_index.map { |(s,row),j| target_name(s,row,j) })
        return unless pos
        s,row=targets[pos]
        ordinal=building_ordinal(row)
        return unless ordinal
        change do
          id=@project.mark_claim_target(s,row,ordinal)
          @project.claim_on_entry(owner,at,'building',id)
        end
      else
        mode=type.to_s
        case type
        when :power
          spec=[_('Required combat strength as a percentage of the defenders'),150,100..1000]
        when :hold
          spec=[_('Hold time in game seconds'),30,1..3600]
        else
          max=@project.claim_totals(owner)[type==:troops ? 0 : 1]
          if max.zero?
            @notice=type==:troops ? _('This army has no troops.') : _('This army has no buildings.')
            return
          end
          measure=choose(names[type],[_('Percentage of the starting number'),_('Exact number')])
          return unless measure
          if measure.zero?
            mode+='_percent'
            spec=[_('Percentage of the starting number'),50,1..100]
          else
            mode+='_count'
            spec=[_('Count, up to %{number}') % {number:max},1,1..max]
          end
        end
        spec[1]=previous if prior==mode && spec[2].cover?(previous)
        answer=ask([spec])
        return unless answer
        change { @project.claim_on_entry(owner,at,mode,answer.first) }
      end
      current=@project.entry_claims.assoc(owner)
      @notice=[owner_label(owner),current ? claim_condition(owner,*current.drop(1)) : names[:off]].join('. ')
    end
  end
end
