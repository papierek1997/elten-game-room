# frozen_string_literal: true
module GameRoomPowerEmpires
  # Logical positions are hundredths of one map square. Speed is defined in
  # metres/second by the unit, not in squares per simulation step.
  module Movement
    private
    WING_TICKS=12 # Three seconds at four simulation ticks per second.
    def wing_order(list,action,target)
      return :invalid unless target.nil?
      fold=action==:fold_wings
      return :selection unless list.all? { |u| u.kind==:dragon && !!u.wings_folded!=fold }
      return :busy if list.any? { |u| %i[fold_wings spread_wings].include?(u.order&.first) }
      unless list.all? { |u| map.occupiable?(u.sector,fold ? :land : :air) }
        return fold ? :cannot_land : :cannot_take_off
      end
      list.each do |u|
        set_order(u,[action,@tick+WING_TICKS])
        u.engaged_id=u.engaged_until=nil
      end
      :ok
    end

    def finish_wings(u,fold)
      set_order(u,nil)
      return unless map.occupiable?(u.sector,fold ? :land : :air)
      before=u.medium
      u.wings_folded=fold
      # Keep the sector visible while changing the sight footprint.
      visibility(u.seat,u.sector,1,u.kind,u.medium)
      visibility(u.seat,u.sector,-1,u.kind,before)
      fold ? clear_dragon_sight(u) : update_dragon_sight(u)
      u.stride_remainder=0
      u.step_at=nil
      @march_pace.clear
    end

    def prepare_movement
      @stride={}
      @named_groups=Array.new(@seats) { {} }
      @group_revision=Array.new(@seats,0)
      @unit_slot={}
      @march_pace={}
      @remaining_path={}
      @speeds=World::TROOPS.keys.to_h do |kind|
        t=@tree.has?(kind) ? @tree : TechTree.rule_for(kind)
        overrides=t.list(kind,'speed_on_terrain').each_slice(2).to_h.transform_keys(&:to_sym).transform_values(&:to_f)
        [kind,[t.property(kind,'speed',0).to_f,overrides,t.list(kind,'can_use').include?(:horseshoes)]]
      end
      @horse_bonus=@tree.list(:horseshoes,'effect').last.to_f
    end
    def self.walking_dragon_speed(map,sector)
      [map.speed(sector,:land)/100.0,0.05].max
    end
    def own_stride(u)
      return Movement.walking_dragon_speed(map,u.sector)*25.0/map.sector_width if u.wings_folded
      if u.dragon_stage
        flight=DragonGrowth::STAGES.fetch(u.dragon_stage).flight_speed
        return [flight*map.speed(u.sector,:air)/100.0,0.05].max*25.0/map.sector_width
      end
      terrain_stride(u.kind,u.sector,u.seat)
    end
    def terrain_stride(kind,sector,seat)
      terrain=map.types[sector]
      speed,override,horse=@speeds.fetch(kind)
      improved=horse && @known[seat][:horseshoes]
      med=World::TROOPS.fetch(kind).last
      multiplier=map.speed(sector,med)
      @stride[[kind,terrain,multiplier,!!improved]] ||= begin
        v=override.fetch(terrain) { (speed+(improved ? @horse_bonus : 0))*multiplier/100.0 }
        [v,0.05].max*25.0/map.sector_width
      end
    end
    def stride(u)
      search=search_stride(u)
      return search if search
      slot=@unit_slot[u.id]
      return own_stride(u) unless slot
      # The reference computes the slowest member once per group per
      # update, not by comparing every soldier to every other soldier.
      key=u.seat*10+slot
      @march_pace[key] ||= @named_groups[u.seat].fetch(slot).each_key.filter_map do |id|
        v=@owned[u.seat][id]
        own_stride(v) if v && !v.aboard && World::TROOPS.key?(v.kind)
      end.min || own_stride(u)
    end
    def leave_formation(u)
      return unless (slot=@unit_slot.delete(u.id))
      group=@named_groups[u.seat].fetch(slot)
      group.delete(u.id)
      @named_groups[u.seat].delete(slot) if group.empty?
      @march_pace.delete(u.seat*10+slot)
      @group_revision[u.seat]+=1
    end
    def form_group(seat,ids,params)
      return :selection unless ids.is_a?(Array) && ids.size.between?(1,256) && ids.uniq.size==ids.size &&
        ids.all? { |id| @owned[seat].key?(id) }
      return :invalid unless params.is_a?(Array) && params.size==2 && params[0].is_a?(Integer) &&
        params[0].between?(0,9) && [0,1].include?(params[1])
      slot,append=params
      if slot.positive? && append.zero?
        @named_groups[seat][slot]&.keys&.each { |id| leave_formation(@owned[seat].fetch(id)) }
      end
      ids.each do |id|
        next if @unit_slot[id]==slot
        leave_formation(@owned[seat].fetch(id))
        next if slot.zero?
        (@named_groups[seat][slot]||={})[id]=true
        @unit_slot[id]=slot
      end
      @march_pace.delete(seat*10+slot)
      @group_revision[seat]+=1
      :ok
    end
    def walk_to(u,dst,radius=0,crossing:nil)
      x,y=u.plot.divmod(101); tx,ty=dst.divmod(101)
      dx,dy=tx-x,ty-y; d2=dx*dx+dy*dy
      return true if d2<=radius*radius
      return false if u.walk_tick==@tick
      u.walk_tick=@tick
      amount=stride(u)+u.stride_remainder.to_f
      step=amount.floor; u.stride_remainder=amount-step
      return false if step.zero?
      d=Math.sqrt(d2)
      xx,yy=if d<=step
        [tx,ty]
      else
        [(x+dx*step/d).round.clamp(0,100),(y+dy*step/d).round.clamp(0,100)]
      end
      u.plot=xx*101+yy
      update_dragon_sight(u) if u.kind==:dragon
      step_sound(u,u.sector,crossing)
      (tx-xx)**2+(ty-yy)**2<=radius*radius
    end
    # A group passes a gate in lanes and gathers around the indicated square,
    # rather than piling every soldier onto exactly the same sound/pixel.
    # Stable offsets need no all-pairs collision scan or extra network traffic.
    def formation_offset(id)
      (((id*7)%13)-6)*[metres(0.35),3].min
    end
    def gathering_point(u)
      Terrain.point(formation_offset(u.id),formation_offset(u.id.div(13)+u.id*3))
    end
    def free_landings(sector,medium,origin:Terrain::CENTER,maximum:144)
      # Original bodies have a 0.35 m diameter and each layer accepts at
      # most 144 residents. A stable centre-out grid avoids a pile at the
      # caster, without searching every previously relocated soldier.
      occupants=@sites[sector].each_value.filter_map do |v|
        v.plot if (v.medium || :land)==medium && !v.aboard
      end
      limit=[144-occupants.size,maximum].min
      return [] if limit<=0
      pitch=[(35.0/map.sector_width).ceil,1].max
      cx,cy=origin.divmod(101).map { |v| v.clamp(2,98) }
      cells=occupants.to_h { |at| x,y=at.divmod(101); [[(x-cx).fdiv(pitch).round,(y-cy).fdiv(pitch).round],true] }
      points=[]; bound=[cx-2,98-cx,cy-2,98-cy].max/pitch
      (0..bound).each do |r|
        (-r..r).each do |x|
          ys=x.abs==r ? (-r..r) : [-r,r]
          ys.each do |y|
            next if cells[[x,y]]
            px=cx+x*pitch; py=cy+y*pitch
            next unless px.between?(2,98) && py.between?(2,98)
            points<<px*101+py
            return points if points.size>=limit
          end
        end
      end
      points
    end
    def unit_crossing(from,to)
      dx=to%map.width-from%map.width; dy=to/map.width-from/map.width
      # A wraparound exit points outwards at both ends.
      dx=-dx if dx.abs>1; dy=-dy if dy.abs>1
      [dx<=>0,dy<=>0]
    end
  end
end
