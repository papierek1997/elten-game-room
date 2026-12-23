# frozen_string_literal: true
module GameRoomPowerEmpires
  # Channels and the short withdrawal window use simulation ticks. The old
  # journal dialect retains instantaneous conversion and its original range.
  module Conversion
    CONVERSION_AWARE=%i[mage necromancer priest dark_archer rider dragon catapult
      air_transport gunship boat destroyer battleship submarine stone_golem].freeze

    # Before journal 24 a surrender ended the battle although the map also
    # demanded the defeat of its neutral army.
    def legacy_surrender_rules!
      raise ArgumentError, 'surrender rules already in use' unless @tick.zero?
      @legacy_surrender=true
    end

    def legacy_strategy_rules!
      raise ArgumentError, 'strategy rules already in use' unless @tick.zero?
      @legacy_strategy_rules=true
    end

    private
    def advance_strategy
      advance_conversions
      advance_abandonment
      advance_searches
    end
    def conversion_eligible?(u)
      u && u.kind!=:rune_circle && !u.aboard &&
        (@legacy_strategy_rules || !@passengers[u.id]&.any?)
    end

    def spell_range(spell)
      metres(spell==:conversion && !@legacy_strategy_rules ? 12 :
        @tree.property(Development::ABILITY.fetch(spell),'effect_range',6))
    end

    def conversion_distance(caster,victim)
      x,y=caster.plot.divmod(101); xx,yy=victim.plot.divmod(101)
      xx+=(victim.sector%map.width-caster.sector%map.width)*100
      yy+=(victim.sector/map.width-caster.sector/map.width)*100
      (xx-x)**2+(yy-y)**2
    end

    def begin_conversion(caster,victim,cost)
      duration=if World::BUILDINGS.key?(victim.kind)
        abandoned?(victim) ? 40 : 80
      else
        24+8*([victim.places,1].max-1)
      end
      set_order(caster,[:converting,victim.id,victim.sector])
      (@conversions||={})[caster.id]=[victim.id,victim.seat,@tick+duration,caster.order]
      caster.mana,caster.mana_tick=available_mana(caster)-cost,@tick
      caster.spell_at=@tick+Development::MAGIC.fetch(:conversion)[3]
      notice(caster.seat,:conversion_started,victim.sector,[victim.kind,victim.unit_number])
      if victim.seat<@public_seats && (World::BUILDINGS.key?(victim.kind) || CONVERSION_AWARE.include?(victim.kind))
        # Also distinguish a cancel/retry in the same simulation tick.
        @conversion_serial=(@conversion_serial || 0)+1
        notice(victim.seat,:conversion_attempt,victim.sector,[victim.kind,victim.unit_number,@conversion_serial])
      end
      :ok
    end

    def advance_conversions
      @conversion_grace&.delete_if { |id,row| row[1]<=@tick || !@entities.key?(id) }
      return unless @conversions
      @conversions.keys.each do |id|
        row=@conversions[id]
        next unless row # An earlier completion may have converted this caster.
        victim_id,owner,due,order=row
        caster=@entities[id]; victim=@entities[victim_id]
        valid=caster && caster.order.equal?(order) && conversion_eligible?(victim) && victim.seat==owner &&
          !allied?(caster.seat,owner) && visible?(caster.seat,victim.sector) && perceived?(caster.seat,victim) &&
          conversion_distance(caster,victim)<=spell_range(:conversion)**2
        next if valid && @tick<due
        @conversions.delete(id)
        set_order(caster,nil) if caster && caster.order.equal?(order)
        if valid
          complete_conversion(caster,victim)
        elsif caster
          notice(caster.seat,:conversion_interrupted,caster.sector,:conversion)
        end
      end
    end

    def complete_conversion(caster,victim)
      previous=victim.seat; team=@teams[previous]
      notice(previous,:lost,victim.sector,victim.kind,victim.plot,silent:true) if previous<@public_seats
      convert_entity(victim,caster.seat)
      @cast_at[caster.seat][:conversion]=@tick
      notice(caster.seat,:spell,victim.sector,:conversion)
      return unless World::TROOPS.key?(victim.kind)
      (@conversion_grace||={})[victim.id]=[team,@tick+8]
      # A ship cannot walk to the priest, nor can troops cross a wall.
      return if !@legacy_order_rules && !map.next_step(victim.sector,caster.sector,victim.medium,@teams[victim.seat])
      set_order(victim,[:position,caster.sector,caster.plot])
      set_priority(victim,true)
    end

    def conversion_protected?(u,team,focus)
      !focus && (row=@conversion_grace&.[](u.id)) && row[0]==team && row[1]>@tick
    end

    def forget_conversion(u)
      @conversions&.delete(u.id)
      @conversion_grace&.delete(u.id)
    end
  end
end
