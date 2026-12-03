# frozen_string_literal: true

module GameRoomRTS
  # Positions are hundredths of a square. Ranges in the rules are metres,
  # not squares: the same bow must not reach across a 12-metre or
  # 24-metre square just because the two armies can see one another.
  module Combat
    Weapon=Struct.new(:max,:min,:air,:ballistic,:longbow,:splash,:power,:period,:cue,:impact)

    private

    def prepare_weapons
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
      @menace=(World::TROOPS.keys+World::BUILDINGS.keys).to_h do |k|
        power=@weapons[k]&.power.to_f
        [k,power.positive? ? power : World::TRANSPORT.fetch(k,0)*2]
      end
      @combat_near={}
      @extra_reach=Hash.new { |table,levels| table[levels]=metres(levels) }
    end

    def metres(value); (Float(value)*100/map.sector_width).round; end
    def elevation(u,s)
      World::TROOPS[u.kind]&.last==:air ? 2 : map.height_at(s)+@height_bonus.fetch(u.kind,0)
    end

    # The index is shared by all units of an army for this tick. Coincident
    # units occupy one bucket; no list of all enemies is built per soldier.
    def contacts(team,seat,sector,air,cache,focus=nil)
      cache[[team,sector,air,focus]] ||= begin
        x,y=sector%map.width,sector/map.width
        area=@combat_near[sector] ||= ([sector]+[-1,0,1].product([-1,0,1]).filter_map do |dx,dy|
          map.locate(x+dx,y+dy) unless dx.zero? && dy.zero?
        end).freeze
        area.filter_map do |s|
          next unless visible?(seat,s)
          dx,dy=(s%map.width-x)*100,(s/map.width-y)*100
          # Adjacent shooters use different relative coordinates but see
          # the same objects. Build the sector index once per team/layer.
          batch=cache[[:targets,team,s,air,focus]] ||= sector_targets(team,seat,s,air,focus)
          [s,dx,dy,batch] if batch.first
        end
      end
    end

    def sector_targets(team,seat,s,air,focus)
      positions={}
      x0=y0=101; x1=y1=-1; lowest=nil
      @sites[s].each_value do |v|
        next if @teams[v.seat]==team || (!air && World::TROOPS[v.kind]&.last==:air) || !perceived?(seat,v)
        next if focus && (s!=focus[1] || v.kind!=focus[2] || focus[3] && v.id!=focus[3])
        height=elevation(v,s); key=[v.plot,height]; power=@menace.fetch(v.kind)
        prev=positions[key]
        next if prev && (prev[3]>power || prev[3]==power && prev[4]<v.id)
        px,py=v.plot.divmod(101)
        positions[key]=[px,py,height,power,v.id,v]
        x0=px if px<x0; x1=px if px>x1; y0=py if py<y0; y1=py if py>y1
        lowest=height if !lowest || height<lowest
      end
      return [] if positions.empty?
      [positions.values.sort_by! { |row| -row[3] },x0,y0,x1,y1,lowest]
    end

    def firing_solution(u,platform,weapon,near,solutions)
      s=platform.sector
      longbow=weapon.longbow && @known[u.seat][:longbows]
      h=elevation(platform,s)
      key=[@teams[u.seat],u.kind,s,platform.plot,h,!!longbow,!!u.aboard,u.order&.first==:focus_fire ? u.order : nil]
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
          positions.each do |xx,yy,height,power,id,v|
            next if closed && !barrier_facing?(v,s)
            break if power<vp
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

    def approach_contact(u,point)
      dx,dy,back=point
      dx,dy=-dx,-dy if back
      dx=(u.id.even? ? 1 : -1) if dx.zero? && dy.zero? && back
      x,y=u.plot.divmod(101)
      walk_to(u,(x+dx).clamp(0,100)*101+(y+dy).clamp(0,100))
    end

    def shot_hits?(platform,weapon,v,passenger:false)
      return true if weapon.max<@two_metres
      chance=100
      if World::TROOPS[v.kind]&.last!=:air && map.height_at(platform.sector)<map.height_at(v.sector) &&
          elevation(platform,platform.sector)<elevation(v,v.sector)
        chance=50
      end
      chance=chance*(100-map.cover(v.sector,World::TROOPS[v.kind]&.last))/100
      chance*=platform_accuracy(platform,passenger:passenger)
      chance==100 || @shot_random.rand(100)<chance
    end
    def retreats?(u,weight)
      return false unless u.stance==:defensive || !u.stance && World::WORKERS.include?(u.kind)
      return false if u.aboard || @imperative_orders.key?(u.id) || [:hold,:block,:focus_fire].include?(u.order&.first)
      s=u.sector; team=@teams[u.seat]
      strength=->(square) { weight[[team,square]] ||= @sites[square].each_value.sum do |v|
        next 0 if v.unfinished || !@weapons[v.kind] || !perceived?(u.seat,v)
        @weapons[v.kind].power * (@teams[v.seat]==team ? 1 : -1)
      end }
      now=strength.call(s)
      return false unless now.negative?
      next_s=([u.previous_sector]+map.exits(s)).compact.uniq.find { |dest|
        map.crossing(s,dest) && map.passable?(s,dest,team) && map.occupiable?(dest,World::TROOPS[u.kind][5]) && strength.call(dest)>now }
      return false unless next_s
      set_order(u,[:move,next_s]); set_priority(u,true)
      true
    end
    def combat
      exchanges={}
      lists={}; solutions={}; harm=Hash.new(0); dealers={}; approaches=[]; splashes={}; weight={}; attacks=Hash.new(0); outgoing=Hash.new(0)
      @entities.each_value do |u|
        weapon=@weapons[u.kind]
        next if u.order&.first==:board_wait
        next unless weapon && !u.unfinished && !@upgrades.key?(u.id) && !@refits.dig(u.id,:active) && !@panic.key?(u.id) && @tick>=u.attack_at
        # A forced non-combat assignment takes precedence over opportunistic
        # fighting. Explicit attack and hold orders still need their weapons.
        next if u.order && @imperative_orders[u.id].equal?(u.order) &&
          !%i[advance patrol focus_fire hold].include?(u.order.first)
        platform=u.aboard ? @entities[u.aboard] : u
        next unless platform
        next if u.aboard && !passenger_can_fire?(u,platform)
        next if u.aboard && weapon.max<@two_metres && World::TROOPS[platform.kind]&.last==:air
        focus=u.order&.first==:focus_fire ? u.order : nil
        near=contacts(@teams[u.seat],u.seat,platform.sector,weapon.air,lists,focus)
        next if near.empty?
        next if retreats?(u,weight)
        victim,point=firing_solution(u,platform,weapon,near,solutions)
        unless victim
          if point && !u.aboard && World::TROOPS.key?(u.kind) && (!u.order || %i[move position advance patrol focus_fire].include?(u.order[0]))
            approaches<<[u,point]
            u.engaged_id=point[3]
            u.engaged_until=@tick+1
          end
          next
        end
        outgoing[[u.seat,victim.sector]] |= weapon.max<@two_metres ? 1 : 2
        if (u.kind==:zombie || u.kind==:skeleton) && (u.attack_at.zero? || @tick>u.attack_at)
          activity(platform.sector,:undead_attack,platform.plot,source:u)
        end
        activity(platform.sector,weapon.cue,platform.plot,source:u) if weapon.cue

        atk=@known[u.seat]; boosts=@bonuses.fetch(u.kind)
        power=weapon.power+(atk[:steel] ? boosts[0] : 0)+(atk[:shafts] ? boosts[1] : 0)
        struck=if weapon.splash>0
          splashes[[@teams[u.seat],victim.sector,victim.plot,weapon.splash,weapon.air]] ||= begin
            cx,cy=victim.plot.divmod(101)
            @sites[victim.sector].each_value.select do |v|
              next false if allied?(v.seat,u.seat) || !weapon.air && World::TROOPS[v.kind]&.last==:air
              xx,yy=v.plot.divmod(101); (xx-cx)**2+(yy-cy)**2<=weapon.splash**2
            end
          end
        else
          [victim]
        end
        struck.each do |v|
          exchanges[[u.seat,platform.sector,v.seat,v.sector]]=true
          record_incoming(u,v,weapon)
          # A shot in range is an attack even when it misses or the hull
          # absorbs it. Keep the same incident alive through inaccurate fire.
          attacks[[v.seat,v.sector]] |= weapon.max<@two_metres ? 1 : 2
          damage=hit_damage(u,v,power)
          unless shot_hits?(platform,weapon,v,passenger:!!u.aboard)
            activity(v.sector,:miss,v.plot,source:v)
            next
          end
          harm[v.id]+=damage
          ignite(u,v)
          dealers[v.id]=u.seat if harm[v.id]>=v.hp && !dealers.key?(v.id)
          impact=weapon.impact
          impact=:steel_hit if impact==:melee && atk[:steel]
          impact=:shaft_hit if impact==:arrow_hit && atk[:shafts]
          activity(v.sector,impact,v.plot,source:v) if impact
        end
        u.engaged_id=victim.id
        u.engaged_until=u.attack_at=@tick+weapon.period
      end
      approaches.each { |u,p| approach_contact(u,p) }
      report_combat_activity(exchanges,attacks,outgoing)
      harm.each do |id,damage|
        u=@entities[id]; next unless u # a lost transport can also lose its passengers
        u.hp-=damage
        if u.hp<=0
          kill(u,killer:dealers[id])
        end
      end
    end

    def report_combat_activity(exchanges,attacks,outgoing)
      exchanges.each_key { |exchange| record_sector_exchange(*exchange) }
      combat_incidents(attacks,@army_alerts,:attack)
      @offensive_alerts ||= Array.new(@seats) { {} }
      combat_incidents(outgoing,@offensive_alerts,:offensive)
    end

    def combat_incidents(attacks,history,kind)
      attacks.each do |(seat,sector),mode|
        previous=history[seat][sector]
        fresh=!previous || @tick-previous[0]>32
        combined=fresh ? mode : previous[1] | mode
        history[seat][sector]=[@tick,combined]
        # A continuous fight is one incident, not another alarm every eight
        # seconds. A new weapon class can update it once to a mixed fight.
        next unless fresh || combined!=previous[1]
        notice(seat,kind,sector,{1=>:melee,2=>:ranged,3=>:mixed}.fetch(combined))
      end
    end
  end
end
