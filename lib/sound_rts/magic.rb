# frozen_string_literal: true

module GameRoomRTS
  module Magic
    private
    def available_mana(u)
      return 0 unless u.mana
      rate=@tree.property(u.kind,'mana_regen',0).to_i
      [@tree.property(u.kind,'mana_max',0).to_i,u.mana+(@tick-u.mana_tick).div(4)*rate].min
    end
    def lent_unit(seat,kind,s,life=nil,wounded:false)
      u=create(seat,kind,s)
      @economies[seat].receive_unit(Training::UNITS.fetch(kind)[2])
      u.hp=[u.hp.div(3),1].max if wounded
      @summons[u.id]=@tick+life if life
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
      unit_kind=detail if detail.is_a?(Symbol)
      return :spell if unit_kind && (spell!=:conversion || !(World::TROOPS.key?(unit_kind) || World::BUILDINGS.key?(unit_kind)))
      return :spell unless detail.nil? || unit_kind || detail.is_a?(Integer) && detail.between?(0,10200)
      return :spell if object && (spell!=:conversion || !object.is_a?(Integer))
      self_cast=%i[raise_dead resurrection].include?(spell)
      point=self_cast ? caster.plot : detail.is_a?(Integer) ? detail : Terrain::CENTER
      radius=metres(@tree.property(Development::ABILITY[spell],'effect_radius',6))
      return :cooldown if caster.spell_at.to_i>@tick
      return :sector unless map.sector?(target)
      return :sector unless spell==:vision || visible?(seat,target)
      d=map.distance(caster.sector,target)
      return :mana if available_mana(caster)-(from_transport ? 0 : @mana_reservations.fetch(caster.id,0))<rule[2]
      effect=@tree.list(Development::ABILITY.fetch(spell),'effect')
      friendly=->(u) { allied?(u.seat,seat) }
      victim=nil
      if spell==:conversion
        victim=object ? @entities[object] : @sites[target].each_value.find { |u| (!unit_kind || u.kind==unit_kind) && !friendly.call(u) && perceived?(seat,u) }
        return :no_target unless victim && !victim.aboard && !friendly.call(victim) &&
          (!unit_kind || victim.kind==unit_kind) && visible?(seat,victim.sector) && perceived?(seat,victim)
        target=victim.sector; point=victim.plot; object=victim.id
      end
      if !from_transport && %i[conversion storm blight exorcism].include?(spell)
        approaching=approach_spell(caster,spell,target,detail,object,point,travelling)
        return approaching if approaching
      end
      if from_transport
        displaced=transport_spell_attempt(caster,from_transport,spell,target,point,rule)
        return :ok unless displaced
        target,point=displaced
      end
      case spell
      when :vision
        sight_spell(seat,target,effect.fetch(1).to_i*4)
      when :summon_dragon
        return :sector unless target==caster.sector && map.occupiable?(target,:air)
        effect.fetch(2).to_i.times { lent_unit(seat,TechTree.kind(effect.fetch(3)),target,effect.fetch(1).to_i*4) }
      when :conversion
        convert_entity(victim,seat)
      when :recall
        return :no_target unless recall_troops(caster, seat, target, point, radius)
      when :raise_dead,:resurrection
        return :sector unless d.zero?
        candidates=[]
        around_point(target,point,radius) do |s,dist|
          Array(@corpses[s]).each_with_index do |corpse,i|
            owner,_,expiry,at=corpse
            d2=dist.call(at || Terrain::CENTER)
            candidates<<[d2,s,i,corpse] if expiry>@tick && d2<=radius**2 && (spell!=:resurrection || owner==seat)
          end
        end
        return :no_target if candidates.empty?
        limit=spell==:resurrection ? effect.fetch(1).to_i : effect.size-2
        candidates.sort_by { |v| v.first(3) }.first(limit).each_with_index do |(_,s,_,corpse),i|
          _,k,_,at=corpse
          u=spell==:resurrection ? lent_unit(seat,k,s,nil,wounded:true) : lent_unit(seat,TechTree.kind(effect.fetch(2+i)),s,effect.fetch(1).to_i*4)
          u.plot=at || Terrain::CENTER
          @corpses[s].delete_at(@corpses[s].index { |v| v.equal?(corpse) })
          @corpses.delete(s) if @corpses[s].empty?
        end
      when :storm,:blight,:exorcism
        @spell_fields<<[target,spell,@tick+effect.fetch(1).to_i*4,point,seat]
      else
        return :spell
      end
      caster.mana,caster.mana_tick=available_mana(caster)-rule[2],@tick unless from_transport
      caster.spell_at=@tick+rule[3]
      @cast_at[seat][spell]=@tick
      notice(seat,:spell,target,spell)
      :ok
    end
    def recall_troops(caster, seat, target, point, radius)
      return false if caster.sector==target
      nearby=[]
      around_point(target,point,radius) do |s,dist|
        @sites[s].each_value { |u| nearby<<u if dist.call(u.plot)<=radius**2 }
      end
      moved=false; landing={}
      nearby.each do |u|
        next unless u.seat==seat && !u.equal?(caster) && World::TROOPS.key?(u.kind)
        med=World::TROOPS[u.kind].last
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
        reposition(u,where)
        u.plot=at
        set_order(u,nil)
        moved=true
      end
      moved
    end

    def approach_spell(caster,spell,target,detail,object,point,travelling)
      seat=caster.seat
      range=metres(@tree.property(Development::ABILITY.fetch(spell),'effect_range',6))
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

    def convert_entity(u,to)
      from=u.seat
      return if from==to
      record_neutralization(u,to)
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
        visibility(from,u.sector,-1,u.kind)
        visibility(to,u.sector,1,u.kind)
        if detector?(u)
          detector(from,u.sector,-1)
          detector(to,u.sector,1)
        end
      end
      building=World::BUILDINGS.key?(u.kind)
      if building
        decommission(u) unless u.unfinished
      else
        food=Training::UNITS.fetch(u.kind)[2]
        @economies[from].release_unit(food)
        @economies[to].receive_unit(food)
      end
      u.seat=to
      if building
        commission(u) unless u.unfinished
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
      @passengers[u.id]&.each_key { |id| convert_entity(@entities.fetch(id),to) }
    end
    def advance_magic
      return unless (@tick%4).zero?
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
          u.hp-=@field_damage.fetch(spell)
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
            next unless team==@teams[u.seat] && (stats=World::TROOPS[u.kind]) && u.hp<stats.first &&
              @tree.property(u.kind,'is_healable','1')!='0' && dist.call(u.plot)<=radius**2
            u.hp=[stats.first,u.hp+amount].min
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
