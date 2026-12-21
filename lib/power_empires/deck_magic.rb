# frozen_string_literal: true
module GameRoomPowerEmpires
  module DeckMagic
    DECK_SPELLS=%i[storm blight].freeze
    private
    def order_deck_cast(units,target)
      return :spell unless units.one? && target.is_a?(Array) && target.size.between?(2,3) && DECK_SPELLS.include?(target[0])
      return :cooldown if opening_truce?
      ship=units.first; spell,sector,point=target
      return :transport unless deck_equipped?(ship)
      return :busy if @refits.key?(ship.id) || @deck_casts.key?(ship.id)
      return :sector unless map.sector?(sector) && visible?(ship.seat,sector)
      return :spell unless point.nil? || point.is_a?(Integer) && point.between?(0,10200)
      return :prerequisite unless spell_available?(ship.seat,spell)
      rule=Development::MAGIC.fetch(spell)
      refresh_deck(ship)
      occupants=(@deck_slots[ship.id] || []).compact.map(&:first)
      candidates=deck_passengers(ship).select { |v| v.kind==rule[0] && available_mana(v)-@mana_reservations.fetch(v.id,0)>=rule[2] && v.spell_at.to_i<=@tick }
      caster=candidates.min_by { |v| [occupants.include?(v.id) ? 0 : 1,v.id] }
      return :mana unless caster
      destination=deck_destination(ship,spell,sector,point || Terrain::CENTER)
      return :route unless destination
      set_order(ship,[:deck_cast,*target])
      slot=@deck_slots[ship.id].index { |s| s && s[0]==caster.id } || 0
      @mana_reservations[caster.id]=rule[2]
      @deck_casts[ship.id]={spell:spell,sector:sector,point:point || Terrain::CENTER,caster:caster.id,slot:slot,destination:destination}
      refresh_deck(ship)
      :ok
    end

    def deck_destination(ship,spell,sector,point)
      range=metres(@tree.property(Development::ABILITY.fetch(spell),'effect_range',6))
      tx,ty=point.divmod(101); tx+=sector%map.width*100; ty+=sector/map.width*100
      medium=World::TROOPS.fetch(ship.kind).last
      span=(range+99)/100+1
      (-span..span).flat_map do |dy|
        (-span..span).filter_map do |dx|
          s=map.locate(sector%map.width+dx,sector/map.width+dy)
          next unless s && map.occupiable?(s,medium)
          x=(tx-s%map.width*100).clamp(0,100); y=(ty-s/map.width*100).clamp(0,100)
          next if (s%map.width*100+x-tx)**2+(s/map.width*100+y-ty)**2>range**2
          route=map.routes_to(s,medium,@teams[ship.seat])
          distance=route&.last&.[](ship.sector)
          [distance,s,x*101+y] if distance
        end
      end.min&.drop(1)
    end

    def advance_deck_cast(ship)
      task=@deck_casts[ship.id]; caster=@entities[task[:caster]]
      unless caster && caster.aboard==ship.id && spell_available?(ship.seat,task[:spell])
        notice(ship.seat,:queue_failed,ship.sector,ship.kind)
        set_order(ship,nil); return
      end
      return if @panic.key?(ship.id) || defensive_cast_retreat(ship)
      range=metres(@tree.property(Development::ABILITY.fetch(task[:spell]),'effect_range',6))
      x,y=ship.plot.divmod(101); xx,yy=task[:point].divmod(101)
      dx=(task[:sector]%map.width-ship.sector%map.width)*100+xx-x
      dy=(task[:sector]/map.width-ship.sector/map.width)*100+yy-y
      if dx*dx+dy*dy>range*range
        s,p=task[:destination]
        ship.sector==s ? walk_to(ship,p) : move(ship,s)
        return
      end
      slot=@deck_slots[ship.id][task[:slot]]
      return unless slot && slot[0]==caster.id && slot[1]<=@tick
      result=cast(caster,task[:spell],task[:sector],task[:point],from_transport:ship)
      notice(ship.seat,:queue_failed,ship.sector,ship.kind) unless result==:ok
      set_order(ship,nil)
      refresh_deck(ship)
    end

    def cancel_deck_cast(ship)
      task=@deck_casts.delete(ship.id)
      @mana_reservations.delete(task[:caster]) if task
      @cast_retreat.delete(ship.id)
    end

    def transport_spell_attempt(caster,ship,spell,target,point,rule)
      caster.mana,caster.mana_tick=available_mana(caster)-rule[2],@tick
      caster.spell_at=@tick+rule[3]
      @cast_at[caster.seat][spell]=@tick
      if @shot_random.rand(100)>=80
        notice(caster.seat,:spell_failed,ship.sector,spell)
        return nil
      end
      accuracy=platform_accuracy(ship)*(100-map.cover(target,:land))/100.0
      accuracy*=0.5 if elevation(ship,ship.sector)<map.height_at(target)
      @shot_random.rand<accuracy ? [target,point] : scatter_spell(target,point)
    end

    def scatter_spell(sector,point)
      angle=@shot_random.rand*Math::PI*2
      radius=metres(6+@shot_random.rand*6)
      x,y=point.divmod(101)
      x=(sector%map.width*100+x+Math.cos(angle)*radius).round
      y=(sector/map.width*100+y+Math.sin(angle)*radius).round
      return nil unless x.between?(0,map.width*100-1) && y.between?(0,map.height*100-1)
      [map.locate(x/100,y/100),(x%100)*101+y%100]
    end
  end
end
