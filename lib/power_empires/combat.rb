# frozen_string_literal: true
require_relative 'speech_priority'

module GameRoomPowerEmpires
  # Positions are hundredths of a square. Ranges in the rules are metres,
  # not squares: the same bow must not reach across a 12-metre or
  # 24-metre square just because the two armies can see one another.
  module Combat
    Weapon=Struct.new(:max,:min,:air,:ballistic,:longbow,:splash,:power,:period,:cue,:impact)
    # One shooter's attack this tick, and what all attacks of the tick add up to.
    Shot=Struct.new(:unit,:platform,:victim,:weapon,:power,:atk,:attack_mode,:besieging)
    Tally=Struct.new(:exchanges,:attacks,:harm,:dealers)

    # A passenger fires from the carrier's level. Even a dark archer
    # needs a clear path for the arrow before its magical component hits.
    def self.bridge_filter(shooter,platform,bridge)
      return if FleetRules::CASTERS.include?(shooter)
      return :above unless FleetRules::SHIPS.include?(platform)
      :ships if bridge
    end

    def self.bridge_blocks?(filter,target,bridge)
      case filter
      when :above then bridge && FleetRules::SHIPS.include?(target)
      when :ships then !FleetRules::SHIPS.include?(target)
      end
    end

    private

    def blocked_focus?(u,sector,kind)
      return false unless @bridges
      filter=Combat.bridge_filter(u.kind,u.kind,@bridges[u.sector])
      Combat.bridge_blocks?(filter,kind,@bridges[sector])
    end

    def prepare_weapons
      # Legacy land-only bridges have no underwater level.
      @bridges=nil
      map.types.each_with_index do |type,s|
        next unless type==:bridge && map.occupiable?(s,:water) && map.occupiable?(s,:land)
        (@bridges||={})[s]=true
      end
      @weapons={}
      @armor={}; @bonuses={}; @minimum_hit=@tree.property(:parameters,'minimal_damage',0.17).to_f
      (World::TROOPS.keys+World::BUILDINGS.keys).each do |kind|
        t=@tree.has?(kind) ? @tree : TechTree.rule_for(kind)
        @armor[kind]=t.property(kind,'armor',0).to_f
        skills=t.list(kind,'can_use')
        @bonuses[kind]=[skills.include?(:steel) ? t.property(kind,'damage_bonus',0).to_f : 0,
          skills.include?(:shafts) ? 1.5 : 0,skills.include?(:mail) ? t.property(kind,'armor_bonus',0).to_f : 0,skills.include?(:leathers) ? 0.5 : 0]
      end
      @height_bonus=(World::TROOPS.keys+World::BUILDINGS.keys).to_h { |k| [k,@tree.property(k,'bonus_height',0).to_i] }
      @metre,@two_metres,@contact_margin=metres(1),metres(2),metres(0.35)
      (World::TROOPS.keys+[:guard,:cannon_tower]).each do |kind|
        next unless @tree.has?(kind)
        power=@tree.property(kind,'damage',0).to_f
        period=[(@tree.property(kind,'cooldown',0).to_f*4).round,1].max
        next if power.zero?
        cue,impact=case kind
        when :archer,:dark_archer,:skeleton,:destroyer then [:arrow,:arrow_hit]
        when :guard then [:arrow,:shaft_hit]
        when :catapult,:cannon_tower,:battleship,:dragon then [:siege_launch,:siege_hit]
        when :mage,:gunship then [:cast,:magic_hit]
        when :worker,:peon then [nil,:tool_hit]
        when :infantry,:grunt,:rider,:zombie then [nil,:melee]
        else [nil,nil]
        end
        @weapons[kind]=Weapon.new(metres(@tree.property(kind,'range',1)),metres(@tree.property(kind,'minimal_range',0)),
          @tree.list(kind,'target_types').include?('air'),@tree.property(kind,'is_ballistic')=='1',
          @tree.list(kind,'can_use').include?(:longbows),metres(@tree.property(kind,'damage_radius',0)),power,period,cue,impact)
      end
      prepare_dragon_attacks
      @menace=(World::TROOPS.keys+World::BUILDINGS.keys).to_h do |k|
        power=@weapons[k]&.power.to_f
        [k,power.positive? ? power : World::TRANSPORT.fetch(k,0)*2]
      end
      @combat_near={}
      @extra_reach=Hash.new { |table,levels| table[levels]=metres(levels) }
    end

    def metres(value); (Float(value)*100/map.sector_width).round; end
    def elevation(u,s)
      u.medium==:air ? 2 : map.height_at(s)+@height_bonus.fetch(u.kind,0)
    end

    # The index is shared by all units of an army for this tick. Coincident
    # units occupy one bucket; no list of all enemies is built per soldier.
    def contacts(team,seat,sector,air,cache,focus=nil,layer=nil)
      cache[[team,sector,air,focus,layer]] ||= begin
        x,y=sector%map.width,sector/map.width
        area=@combat_near[sector] ||= ([sector]+[-1,0,1].product([-1,0,1]).filter_map do |dx,dy|
          map.locate(x+dx,y+dy) unless dx.zero? && dy.zero?
        end).freeze
        area.filter_map do |s|
          next unless visible?(seat,s)
          dx,dy=(s%map.width-x)*100,(s/map.width-y)*100
          # Adjacent shooters use different relative coordinates but see
          # the same objects. Build the sector index once per team/layer.
          batch=cache[[:targets,team,s,air,focus,layer]] ||= sector_targets(team,seat,s,air,focus,layer)
          [s,dx,dy,batch] if batch.first
        end
      end
    end

    def sector_targets(team,seat,s,air,focus,layer=nil)
      return [] if focus && s!=focus[1]
      positions={}
      x0=y0=101; x1=y1=-1; lowest=nil
      @sites[s].each_value do |v|
        next if @teams[v.seat]==team || (!air && v.medium==:air)
        next if focus && (v.kind!=focus[2] || focus[3] && v.id!=focus[3])
        next if layer && Combat.bridge_blocks?(layer,v.kind,@bridges[s])
        next if conversion_protected?(v,team,focus) || abandoned_target_ignored?(v,team,focus)
        next unless perceived?(seat,v)
        height=elevation(v,s); key=[v.plot,height]; power=v.kind==:dragon ? active_weapon(v).power : @menace.fetch(v.kind)
        power+=@mounted[v.id].sum { |gun| @menace[gun.kind] } if @mounted.key?(v.id)
        prev=positions[key]
        next if prev && (prev[3]>power || prev[3]==power && prev[4]<v.id)
        px,py=v.plot.divmod(101)
        positions[key]=[px,py,height,power,v.id,v,passive_building?(v)]
        x0=px if px<x0; x1=px if px>x1; y0=py if py<y0; y1=py if py>y1
        lowest=height if !lowest || height<lowest
      end
      return [] if positions.empty?
      [positions.values.sort_by! { |row| -row[3] },x0,y0,x1,y1,lowest]
    end

    def marching_under_fire?(u)
      u.incoming_until && u.incoming_until>=@tick && %i[move position].include?(u.order&.first)
    end

    def ignore_passive_building?(u,v)
      marching_under_fire?(u) && passive_building?(v)
    end

    def passive_building?(v)
      World::BUILDINGS.key?(v.kind) && !@weapons.key?(v.kind) &&
        !@mounted.key?(v.id) && !@passengers[v.id]&.any? && !exit_structure?(v.kind)
    end

    # The parapet is a firing position for archers only. It does not raise
    # the gate itself, its sight radius, or the reach of melee defenders.
    def firing_height(u,platform)
      height=elevation(platform,platform.sector)
      if %i[gate massive_gate].include?(platform.kind) && %i[archer dark_archer skeleton].include?(u.kind)
        height+=1
      end
      height
    end

    def firing_solution(u,platform,weapon,near,solutions,layer=nil)
      s=platform.sector
      longbow=weapon.longbow && @known[u.seat][:longbows]
      h=firing_height(u,platform)
      marching=!!marching_under_fire?(u)
      key=[@teams[u.seat],u.kind,weapon.max,s,platform.plot,h,!!longbow,!!u.aboard,layer,marching,u.order&.first==:focus_fire ? u.order : nil]
      solutions[key] ||= begin
        x,y=platform.plot.divmod(101)
        reach=weapon.max+(longbow ? @metre : 0)+@contact_margin
        flat=reach*reach; min=weapon.min*weapon.min; ballistic=weapon.ballistic
        melee=weapon.max<@two_metres
        victim=nil; vp=cp=-1; vd=vi=cd=ci=cx=cy=0
        near.each do |other,ox,oy,batch|
          same=other==s; origin_x=x-ox; origin_y=y-oy
          positions,x0,y0,x1,y1,lowest=batch
          next if victim && positions.first[3]<vp
          # Adjacent units outside the farthest possible shot cannot be
          # voluntarily chased in that square. Avoid scanning their army.
          if !same || victim
            far=ballistic && h>lowest ? reach+@extra_reach[h-lowest] : reach
            bx=origin_x<x0 ? x0-origin_x : (origin_x>x1 ? origin_x-x1 : 0)
            by=origin_y<y0 ? y0-origin_y : (origin_y>y1 ? origin_y-y1 : 0)
            next if bx*bx+by*by > far*far
          end
          closed=melee && !same && !(map.crossing(s,other) && map.passable?(s,other,@teams[u.seat]))
          positions.each do |xx,yy,height,power,id,v,passive|
            break if power<vp
            next if marching && passive
            next if closed && !barrier_facing?(v,s)
            dx=xx-origin_x; dy=yy-origin_y; dist=dx*dx+dy*dy
            max=ballistic && h>height ? (reach+@extra_reach[h-height])**2 : flat
            if dist<=max && dist>=min
              if power>vp || dist<vd || dist==vd && id<vi
                vp=power; vd=dist; vi=id; victim=v
              end
            elsif same && !victim && (power>cp || power==cp && (dist<cd || dist==cd && id<ci))
              cp=power; cd=dist; ci=id; cx=dx; cy=dy
            end
          end
        end
        [victim,(!victim && cp>=0 ? [cx,cy,cd<min,ci] : nil)]
      end
    end

    # Reuse the filtered, visible contacts. All idle destroyers in a sector
    # share this scan, including a negative result. Do not follow onto land.
    def approach_coast(ship,near,solutions)
      key=[:coast,@teams[ship.seat],ship.sector]
      unless solutions.key?(key)
        best=nil
        near.each do |sector,_,_,batch|
          next unless coastal_sector?(ship,sector)
          batch.first.each do |_,_,_,power,id,target|
            break if best && power<best[0]
            next if best && power==best[0] && id>=best[1]
            point=coastal_point(ship,target)
            best=[power,id,point] if point
          end
        end
        solutions[key]=best
      end
      return unless (best=solutions[key])
      px,py=best[2].divmod(101)
      [px-ship.plot.div(101),py-ship.plot%101,false,best[1]]
    end

    def approach_contact(u,point)
      dx,dy,back=point
      dx,dy=-dx,-dy if back
      dx=(u.id.even? ? 1 : -1) if dx.zero? && dy.zero? && back
      x,y=u.plot.divmod(101)
      walk_to(u,(x+dx).clamp(0,100)*101+(y+dy).clamp(0,100))
    end

    def uphill_shot?(ground,height,target_ground,target_height,air)
      !air && ground<target_ground && height<target_height
    end

    def shot_hits?(platform,weapon,v,passenger:false,shooter:platform)
      return true if weapon.max<@two_metres
      chance=uphill_shot?(map.height_at(platform.sector),firing_height(shooter,platform),
        map.height_at(v.sector),elevation(v,v.sector),v.medium==:air) ? 50 : 100
      chance=chance*(100-map.cover(v.sector,v.medium))/100
      chance*=platform_accuracy(platform,passenger:passenger)
      chance==100 || @shot_random.rand(100)<chance
    end
    def retreats?(u,weight)
      return false if @search_members&.key?(u.id)
      return false unless u.stance==:defensive || !u.stance && World::WORKERS.include?(u.kind)
      return false if u.aboard || @imperative_orders.key?(u.id) || [:hold,:block,:focus_fire].include?(u.order&.first)
      s=u.sector; team=@teams[u.seat]
      strength=->(square) { weight[[team,square]] ||= @sites[square].each_value.sum do |v|
        next 0 if v.unfinished || !@weapons[v.kind] || !perceived?(u.seat,v)
        next 0 if !@legacy_order_rules && abandoned_target_ignored?(v,team,false)
        active_weapon(v).power * (@teams[v.seat]==team ? 1 : -1)
      end }
      now=strength.call(s)
      return false unless now.negative?
      next_s=([u.previous_sector]+map.exits(s)).compact.uniq.find { |dest|
        map.crossing(s,dest) && map.passable?(s,dest,team) && map.occupiable?(dest,u.medium) && strength.call(dest)>now }
      return false unless next_s
      set_order(u,[:move,next_s]); set_priority(u,true)
      true
    end
    def active_weapon(u)
      u.kind==:dragon ? @dragon_attacks[u.dragon_stage][u.wings_folded ? 1 : 0] : @weapons[u.kind]
    end

    def ready_combatant?(u,weapon)
      weapon && !abandoned_inactive?(u) && !u.unfinished && !@upgrades.key?(u.id) &&
        !@refits.dig(u.id,:active) && !@panic.key?(u.id) && @tick>=u.attack_at &&
        !%i[board_wait scout fold_wings spread_wings].include?(u.order&.first)
    end

    def combat
      # Includes neutral forces, towers, garrisons and passenger weapons.
      # Do not acquire targets, emit alarms or start cooldowns in the truce.
      return if opening_truce?
      sieges=nil
      exchanges={}
      lists={}; solutions={}; harm=Hash.new(0); dealers={}; approaches=[]; splashes={}; weight={}; attacks=Hash.new(0); outgoing=Hash.new(0)
      tally=Tally.new(exchanges,attacks,harm,dealers)
      each_combatant do |u|
        weapon=active_weapon(u)
        next unless ready_combatant?(u,weapon)
        # A forced non-combat assignment takes precedence over opportunistic
        # fighting. Explicit attack and hold orders still need their weapons.
        next if u.order && @imperative_orders[u.id].equal?(u.order) &&
          !%i[advance patrol focus_fire siege hold].include?(u.order.first)
        platform=u.aboard ? @entities[u.aboard] : u
        next unless platform
        next if u.aboard && !passenger_can_fire?(u,platform)
        next if u.aboard && weapon.max<@two_metres && World::TROOPS[platform.kind]&.last==:air
        besieging=u.order&.first==:siege
        if besieging
          victim=siege_victim(u)
          next unless victim
          sieges||={}
          shots=(sieges[[victim.seat,victim.sector]]||={})
          shots[[victim.id,u.sector]]=victim
        else
          focus=u.order&.first==:focus_fire ? u.order : nil
          layer=@bridges && Combat.bridge_filter(u.kind,platform.kind,@bridges[platform.sector])
          near=contacts(@teams[u.seat],u.seat,platform.sector,weapon.air,lists,focus,layer)
          next if near.empty?
          next if retreats?(u,weight)
          victim,point=firing_solution(u,platform,weapon,near,solutions,layer)
          if !victim && !point && !u.order && u.kind==:destroyer && !@legacy_coastal_rules
            point=approach_coast(u,near,solutions)
          end
        end
        unless victim
          if point && !u.aboard && World::TROOPS.key?(u.kind) && (!u.order || search_fighting?(u) || %i[move position advance patrol focus_fire].include?(u.order[0]))
            approaches<<[u,point]
            u.engaged_id=point[3]
            u.engaged_until=@tick+1
          end
          next
        end
        attack_mode=u.kind==:dragon ? 8 : (weapon.max<@two_metres ? 1 : 2)
        outgoing[[u.seat,victim.sector]] |= attack_mode
        @conversion_grace&.delete(u.id)
        if (u.kind==:zombie || u.kind==:skeleton) && (u.attack_at.zero? || @tick>u.attack_at)
          activity(platform.sector,:undead_attack,platform.plot,source:u)
        end
        activity(platform.sector,weapon.cue,platform.plot,source:u) if weapon.cue

        atk=@known[u.seat]; boosts=@bonuses.fetch(u.kind)
        power=weapon.power+(atk[:steel] ? boosts[0] : 0)+(atk[:shafts] ? boosts[1] : 0)
        struck=weapon.splash>0 ? splash_targets(u,victim,weapon,splashes) : [victim]
        shot=Shot.new(u,platform,victim,weapon,power,atk,attack_mode,besieging)
        struck.each { |v| strike(shot,v,tally) }
        u.engaged_id=victim.id
        u.engaged_until=u.attack_at=@tick+weapon.period
      end
      approaches.each { |u,p| approach_contact(u,p) }
      report_combat_activity(exchanges,attacks,outgoing,sieges)
      harm.each do |id,damage|
        u=@entities[id]; next unless u # a lost transport can also lose its passengers
        u.hp-=damage
        if u.hp<=0
          kill(u,killer:dealers[id])
        end
      end
    end

    # Everyone a splash weapon reaches around its victim. Results are shared
    # by shooters of one team aiming at the same spot in the same tick.
    def splash_targets(u,victim,weapon,splashes)
      # A shell can land above or below the deck, never on both levels.
      split=@bridges && @bridges[victim.sector] && !FleetRules::CASTERS.include?(u.kind)
      level=split ? FleetRules::SHIPS.include?(victim.kind) : nil
      splashes[[@teams[u.seat],victim.sector,victim.plot,weapon.splash,weapon.air,level]] ||= begin
        cx,cy=victim.plot.divmod(101)
        @sites[victim.sector].each_value.select do |v|
          next false if allied?(v.seat,u.seat) || !weapon.air && v.medium==:air
          next false if split && FleetRules::SHIPS.include?(v.kind)!=level
          xx,yy=v.plot.divmod(101); (xx-cx)**2+(yy-cy)**2<=weapon.splash**2
        end
      end
    end

    # One shot, fired from its platform at its victim, landing on v.
    def strike(shot,v,tally)
      u,platform,victim,weapon,power,atk=shot.unit,shot.platform,shot.victim,shot.weapon,shot.power,shot.atk
      exchanges,attacks,harm,dealers=tally.exchanges,tally.attacks,tally.harm,tally.dealers
      provoke_abandoned(v,u)
      exchanges[[u.seat,platform.sector,v.seat,v.sector]]=true
      record_incoming(u,v,weapon)
      if !@legacy_march && World::TROOPS.key?(v.kind) && @teams[u.seat]!=@teams[v.seat]
        v.incoming_until=@tick+weapon.period if v.incoming_until.to_i<@tick+weapon.period
      end
      # A shot in range is an attack even when it misses or the hull
      # absorbs it. Keep the same incident alive through inaccurate fire.
      attacks[[v.seat,v.sector]] |= shot.besieging && v.seat==victim.seat ? 4 : shot.attack_mode
      damage=hit_damage(u,v,power)
      unless shot_hits?(platform,weapon,v,passenger:!!u.aboard,shooter:u)
        activity(v.sector,:miss,v.plot,source:v)
        return
      end
      harm[v.id]+=damage
      ignite(u,v)
      dealers[v.id]=u.seat if harm[v.id]>=v.hp && !dealers.key?(v.id)
      impact=weapon.impact
      impact=:steel_hit if impact==:melee && atk[:steel]
      impact=:shaft_hit if impact==:arrow_hit && atk[:shafts]
      activity(v.sector,impact,v.plot,source:v) if impact
    end

    def report_combat_activity(exchanges,attacks,outgoing,sieges)
      exchanges.each_key { |exchange| record_sector_exchange(*exchange) }
      @siege_history&.delete_if { |_,at| @tick-at>32 } if (@tick%32).zero?
      combat_incidents(attacks,@army_alerts,:attack,sieges)
      @offensive_alerts ||= Array.new(@seats) { {} }
      combat_incidents(outgoing,@offensive_alerts,:offensive)
    end

    def combat_incidents(attacks,history,kind,sieges=nil)
      attacks.each do |(seat,sector),mode|
        previous=history[seat][sector]
        fresh=!previous || @tick-previous[0]>32
        # A siege is an incoming attack for quiet periods, but the precise
        # alarm replaces the generic one for shots from this order alone.
        if (shots=sieges&.[]([seat,sector]))
          siege_alerts(seat,sector,shots,!previous || @tick-previous[0]>=SpeechPriority::FIRST_ATTACK_QUIET)
          mode &= ~4
        end
        combined=fresh ? mode : previous[1] | mode
        history[seat][sector]=[@tick,combined]
        # A continuous fight is one incident, not another alarm every eight
        # seconds. A new weapon class can update it once to a mixed fight.
        next if mode.zero?
        next unless fresh || combined!=previous[1]
        # Use the last actual attack, including misses, not the last spoken
        # incident. A long continuous fight may have produced no new notice.
        first_attack=kind==:attack && (!previous || @tick-previous[0]>=SpeechPriority::FIRST_ATTACK_QUIET)
        # A change in the weapons used updates the report but does not
        # start a second charge. Incoming fire keeps its own alarm.
        notice(seat,kind,sector,{1=>:melee,2=>:ranged,8=>:dragon}.fetch(combined,:mixed),
          first_attack:first_attack,silent:kind==:offensive && !fresh)
      end
    end
  end
end
