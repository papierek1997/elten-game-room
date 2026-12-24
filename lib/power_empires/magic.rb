# frozen_string_literal: true
require_relative 'unit_acquisitions'
require_relative 'recall'
require_relative 'conversion'

module GameRoomPowerEmpires
  module Magic
    include UnitAcquisitions
    include Recall
    include Conversion
    private
    def available_mana(u)
      return 0 unless u.mana
      rate=@tree.property(u.kind,'mana_regen',0).to_i
      [@tree.property(u.kind,'mana_max',0).to_i,u.mana+(@tick-u.mana_tick).div(4)*rate].min
    end
    def lent_unit(seat,kind,s,life=nil,wounded:false)
      u=create(seat,kind,s)
      @economies[seat].receive_unit(u.places)
      u.hp=[u.hp.div(3),1].max if wounded
      if life
        @summons[u.id]=@tick+life
        @growing_dragons&.delete(u.id) if kind==:dragon
      end
      u
    end
    def around_point(s,p,radius)
      x,y=p.divmod(101)
      span=(radius+99)/100
      (-span..span).each do |dx|
        (-span..span).each do |dy|
          near=map.locate(s%map.width+dx,s/map.width+dy)
          next unless near
          yield near,->(point) { xx,yy=point.divmod(101); (dx*100+xx-x)**2+(dy*100+yy-y)**2 }
        end
      end
    end
    def cast(caster,spell,target,detail=nil,object=nil,travelling:false,from_transport:nil)
      rule=Development::MAGIC[spell]
      seat=caster.seat
      return :spell unless rule && caster.kind==rule.first && spell_available?(seat,spell)
      return :cooldown if opening_truce? && %i[conversion storm blight exorcism].include?(spell)
      unit_kind=detail if detail.is_a?(Symbol)
      transport=spell==:recall && object && !@legacy_magic_rules
      return :spell if unit_kind && (!(spell==:conversion || transport) || !(World::TROOPS.key?(unit_kind) || World::BUILDINGS.key?(unit_kind)))
      return :spell unless detail.nil? || unit_kind || detail.is_a?(Integer) && detail.between?(0,10200)
      return :spell if object && (!(spell==:conversion || transport) || !object.is_a?(Integer))
      return :spell if spell==:recall && unit_kind && !object
      return :no_target if transport && (!recall_transport?(@entities[object],seat,target) || @entities[object].kind!=unit_kind)
      mana_cost=transport ? 200 : rule[2]
      self_cast=spell==:resurrection || spell==:raise_dead && (@legacy_magic_rules || detail.nil? && target==caster.sector)
      point=self_cast ? caster.plot : detail.is_a?(Integer) ? detail : Terrain::CENTER
      radius=metres(@tree.property(Development::ABILITY[spell],'effect_radius',6))
      return :cooldown if caster.spell_at.to_i>@tick
      return :sector unless map.sector?(target)
      unless spell==:vision || visible?(seat,target)
        return approach_unseen(caster,spell,target,detail,point,travelling)
      end
      d=map.distance(caster.sector,target)
      return :mana if available_mana(caster)-(from_transport ? 0 : @mana_reservations.fetch(caster.id,0))<mana_cost
      effect=@tree.list(Development::ABILITY.fetch(spell),'effect')
      friendly=->(u) { allied?(u.seat,seat) }
      victim=nil
      if spell==:conversion
        victim=object ? @entities[object] : @sites[target].each_value.find { |u| (!unit_kind || u.kind==unit_kind) && !friendly.call(u) && perceived?(seat,u) && conversion_eligible?(u) }
        return :no_target unless victim && !victim.aboard && !friendly.call(victim) &&
          (!unit_kind || victim.kind==unit_kind) && visible?(seat,victim.sector) && perceived?(seat,victim)
        return :no_target unless conversion_eligible?(victim)
        target=victim.sector; point=victim.plot; object=victim.id
      end
      if !from_transport && %i[conversion storm blight exorcism magic_protection].include?(spell)
        approaching=approach_spell(caster,spell,target,detail,object,point,travelling)
        return approaching if approaching
      end
      if spell==:raise_dead && !@legacy_magic_rules
        approaching=approach_raise_dead(caster,target,point,radius,travelling)
        return approaching if approaching
        target=caster.sector; point=caster.plot; d=0
      end
      if from_transport
        displaced=transport_spell_attempt(caster,from_transport,spell,target,point,rule)
        return :ok unless displaced
        target,point=displaced
      end
      return begin_conversion(caster,victim,mana_cost) if spell==:conversion && !@legacy_strategy_rules
      case spell
      when :vision
        sight_spell(seat,target,effect.fetch(1).to_i*4)
      when :summon_dragon
        return :sector unless target==caster.sector && map.occupiable?(target,:air)
        effect.fetch(2).to_i.times { lent_unit(seat,TechTree.kind(effect.fetch(3)),target,effect.fetch(1).to_i*4) }
      when :conversion
        convert_entity(victim,seat)
      when :recall
        return :no_target unless recall_troops(caster, seat, target, point, radius,object)
      when :magic_protection
        return :no_target unless cast_magic_protection(seat,target,point,radius)
      when :raise_dead,:resurrection
        return :sector unless d.zero?
        return :no_target unless raise_corpses(seat,spell,target,point,radius,effect)
      when :storm,:blight,:exorcism
        @spell_fields<<[target,spell,@tick+effect.fetch(1).to_i*4,point,seat]
      else
        return :spell
      end
      caster.mana,caster.mana_tick=available_mana(caster)-mana_cost,@tick unless from_transport
      caster.spell_at=@tick+rule[3]
      @cast_at[seat][spell]=@tick
      notice(seat,:spell,target,spell)
      :ok
    end
    def raise_corpses(seat,spell,target,point,radius,effect)
      candidates=[]
      around_point(target,point,radius) do |s,dist|
        Array(@corpses[s]).each_with_index do |corpse,i|
          owner,_,expiry,at=corpse
          d2=dist.call(at || Terrain::CENTER)
          candidates<<[d2,s,i,corpse] if expiry>@tick && d2<=radius**2 && (spell!=:resurrection || owner==seat)
        end
      end
      return false if candidates.empty?
      limit=spell==:resurrection ? effect.fetch(1).to_i : effect.size-2
      candidates.sort_by { |v| v.first(3) }.first(limit).each_with_index do |(_,s,_,corpse),i|
        _,k,_,at=corpse
        u=spell==:resurrection ? lent_unit(seat,k,s,nil,wounded:true) : lent_unit(seat,TechTree.kind(effect.fetch(2+i)),s,effect.fetch(1).to_i*4)
        record_unit_acquisition(seat,u.kind,:resurrected)
        u.plot=at || Terrain::CENTER
        @corpses[s].delete_at(@corpses[s].index { |v| v.equal?(corpse) })
        @corpses.delete(s) if @corpses[s].empty?
      end
      true
    end

    def legacy_recall_troops(caster, seat, target, point, radius)
      return false if caster.sector==target
      nearby=[]
      around_point(target,point,radius) do |s,dist|
        @sites[s].each_value { |u| nearby<<u if dist.call(u.plot)<=radius**2 }
      end
      moved=false; landing={}
      nearby.each do |u|
        next unless u.seat==seat && !u.equal?(caster) && World::TROOPS.key?(u.kind)
        med=u.medium
        where=caster.sector
        unless map.occupiable?(where,med)
          where=map.adjacent(where).find { |s| map.occupiable?(s,med) } if med==:water
          next unless where && map.occupiable?(where,med)
        end
        # Each recalled unit needs a free place in the receiving square.
        # Build the layer's landing grid once, not once per soldier.
        spots=landing[[where,med]] ||= free_landings(where,med)
        at=spots.shift
        next unless at
        reposition(u,where,at)
        set_order(u,nil)
        moved=true
      end
      moved
    end

    def approach_spell(caster,spell,target,detail,object,point,travelling)
      seat=caster.seat
      range=spell_range(spell)
      x,y=caster.plot.divmod(101); xx,yy=point.divmod(101)
      xx+=(target%map.width-caster.sector%map.width)*100; yy+=(target/map.width-caster.sector/map.width)*100
      if (xx-x)**2+(yy-y)**2>range**2
        px,py=xx.clamp(0,100),yy.clamp(0,100)
        edge=(xx-px)**2+(yy-py)**2<=range**2
        return :route unless edge || map.next_step(caster.sector,target,World::TROOPS.fetch(caster.kind).last,@teams[seat])
        if travelling
          edge ? walk_to(caster,px*101+py) : move(caster,target)
          return :approaching
        end
        set_order(caster,[:cast,spell,target,detail,object]); return :ok
      end
      nil
    end

    def approach_raise_dead(caster,target,point,radius,travelling)
      candidates=[]
      x,y=caster.plot.divmod(101)
      around_point(target,point,radius) do |s,dist|
        Array(@corpses[s]).each_with_index do |corpse,i|
          next unless corpse[2]>@tick
          at=corpse[3] || Terrain::CENTER
          next unless dist.call(at)<=radius**2
          xx,yy=at.divmod(101)
          xx+=(s%map.width-caster.sector%map.width)*100
          yy+=(s/map.width-caster.sector/map.width)*100
          candidates<<[(xx-x)**2+(yy-y)**2,s,i,at]
        end
      end
      nearest=candidates.min_by { |row| row.first(3) }
      return :no_target unless nearest
      return if nearest.first<=radius**2
      _,sector,_,at=nearest
      approach_spell(caster,:raise_dead,sector,at,nil,at,travelling)
    end

    def convert_entity(u,to,acquisition:true)
      from=u.seat
      return if from==to || acquisition && u.kind==:rune_circle
      stop_assembly(u.id)
      claim_casualty(u,converted:true) if acquisition && @claim_watch
      record_neutralization(u,to) if acquisition
      forget_conversion(u)
      @repeat_search&.delete(u.id)
      # Only the abandoned schedule had switched their own work off.
      u.auto_gather=u.auto_repair=nil if !@legacy_order_rules && acquisition && abandoned?(u)
      forget_abandonment(u) if acquisition
      cancel_refit(u,refund:false)
      cancel_deck_cast(u)
      leave_formation(u)
      release_number(u)
      release_construction_worker(u.order[1],u.id) if u.order&.first==:build
      clear_order_queue(u.id)
      @imperative_orders.delete(u.id)
      forget_upgrade(u.id)
      @owned[from].delete(u.id)
      @owned[to][u.id]=u
      @roster_indexes[from]=@roster_indexes[to]=nil
      @roster_versions[from]+=1
      @roster_versions[to]+=1
      unless u.aboard
        visibility(from,u.sector,-1,u.kind,u.medium)
        visibility(to,u.sector,1,u.kind,u.medium)
        unit_detector(u,-1)
        unit_detector(u,1,u.sector,to)
      end
      building=World::BUILDINGS.key?(u.kind)
      if building
        decommission(u) unless u.unfinished
        # The new owner did not pay for this foundation, so cancelling it
        # must not refund the original builder's materials to them.
        (@unpaid_sites||={})[u.id]=true if u.unfinished
      else
        food=u.places
        @economies[from].release_unit(food)
        @economies[to].receive_unit(food)
      end
      clear_dragon_sight(u) if u.kind==:dragon
      u.seat=to
      update_dragon_sight(u) if u.kind==:dragon
      record_unit_acquisition(to,u.kind,:converted) if acquisition
      if building
        commission(u) unless u.unfinished
        # commission already refreshes a finished gate. An unfinished gate
        # still blocks the passage and must change team here.
        if %i[gate massive_gate].include?(u.kind)
          @barriers&.each { |(a,b),gate| map.barrier(a,b,@teams[to]) if gate.equal?(u) }
        end
      end
      assign_number(u)
      construction=u.work if u.unfinished
      set_order(u,nil)
      u.work=construction if u.unfinished
      u.engaged_id=u.engaged_until=nil
      @remaining_path.delete(u.id)
      @passengers[u.id]&.keys&.each { |id| convert_entity(@entities.fetch(id),to,acquisition:acquisition) }
    end
    def advance_magic
      return unless (@tick%4).zero?
      @magic_shields&.delete_if { |id,expiry| expiry<=@tick || !@entities.key?(id) }
      @regenerating.each_value do |u|
        max=maximum_health(u); u.hp=[max,u.hp+@regeneration.fetch(u.kind)].min if u.hp<max
      end
      @summons.keys.each { |id| kill(@entities[id]) if @summons[id] && @summons[id]<=@tick }
      @corpses.delete_if { |_,arr| arr.reject! { |v| v[2]<=@tick }; arr.empty? } if @tick%40==0
      @spell_fields.delete_if do |s,spell,expiry,point,owner|
        next true if @tick>expiry
        targets=[]
        radius=metres(6)
        around_point(s,point || Terrain::CENTER,radius) { |sq,dist| @sites[sq].each_value { |u| targets<<u if dist.call(u.plot)<=radius**2 } }
        targets.each do |u|
          next if spell==:exorcism && @tree.property(u.kind,'is_undead','0')!='1'
          next if spell==:blight && (!World::TROOPS.key?(u.kind) || @tree.property(u.kind,'is_healable','1')=='0')
          record_sector_exchange(owner,s,u.seat,u.sector)
          provoke_abandoned_by(u,owner)
          u.hp-=protected_magic_damage(u,@field_damage.fetch(spell))
          kill(u,killer:(owner unless allied?(u.seat,owner))) if u.hp<=0
        end
        @tick>=expiry
      end
      return if @healers.empty?
      groups=Hash.new(0)
      @healers.each_value { |u| groups[[@teams[u.seat],u.sector,u.plot]]+=(@tree.property(u.kind,'heal_level',0).to_i+(u.kind==:priest && @known[u.seat][:restoration] ? 9 : 0))/7.5 unless u.aboard }
      groups.each do |(team,s,at),amount|
        radius=metres(6)
        around_point(s,at,radius) do |sq,dist|
          @sites[sq].each_value do |u|
            next unless team==@teams[u.seat] && World::TROOPS.key?(u.kind) && u.hp<(max=maximum_health(u)) &&
              @tree.property(u.kind,'is_healable','1')!='0' && dist.call(u.plot)<=radius**2
            tenth=(u.hp*10/max).floor
            u.hp=[max,u.hp+amount].min
            # Heard once for every further tenth of this unit's health.
            activity(u.sector,:healed,u.plot,source:u) if (u.hp*10/max).floor>tenth
          end
        end
      end
    end
    def sight_spell(seat,s,ticks)
      visibility(seat,s,1,:holy_vision)
      detector(seat,s,1)
      (@temporary_vision||=[])<<[@tick+ticks,seat,s]
    end
  end
end
