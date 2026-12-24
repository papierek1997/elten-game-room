# frozen_string_literal: true
module GameRoomPowerEmpires
  module FleetCombat
    FLAMMABLE=%i[hall great_hall farm pig_farm mill barracks orc_barracks stables workshop watchpost gate].freeze
    RESISTANT=%i[castle tower temple lair].freeze
    NONFLAMMABLE=%i[earthwork wall massive_wall rune_circle].freeze
    ARROW_WEAPONS=(FleetRules::ARCHERS+[:guard]).freeze

    private
    def physical_damage(u,v,power)
      return power unless ARROW_WEAPONS.include?(u.kind)
      magic=u.kind==:dark_archer ? 3.0 : 0.0
      physical=power-magic
      physical*=0.2 if World::BUILDINGS.key?(v.kind)
      physical=0 if FleetRules::SHIPS.include?(v.kind) && equipped?(v,:hull)
      physical+magic
    end

    def hit_damage(u,v,power)
      effective=physical_damage(u,v,power)
      return 0 if effective<=0
      defence=@known[v.seat]; bonuses=@bonuses.fetch(v.kind)
      armor=v.kind==:dragon ? DragonGrowth::STAGES.fetch(v.dragon_stage).armor : hull_stats(v)&.last || @armor.fetch(v.kind)
      damage=[@minimum_hit,effective-armor-(defence[:mail] ? bonuses[2] : 0)-(defence[:leathers] ? bonuses[3] : 0)].max
      magical=case u.kind; when :mage,:necromancer then damage; when :dark_archer then [damage,3.0].min; else 0 end
      damage-magical+protected_magic_damage(v,magical)
    end

    def record_incoming(u,v,weapon)
      return if weapon.max<@two_metres || !World::TROOPS.key?(v.kind) ||
        !%i[water air].include?(v.medium)
      # Suppressed fire is a rule for vehicles; a dragon is a living unit.
      return if v.kind==:dragon && !@legacy_order_rules
      # Twelve fixed tick buckets, bounded even under thousands of arrows.
      buckets=(@incoming_fire[v.id]||=Array.new(12))
      index=@tick%12
      buckets[index]=[@tick,0] unless buckets[index]&.first==@tick
      weight=FleetRules::CASTERS.include?(u.kind) ? 4 : (ARROW_WEAPONS.include?(u.kind) ? 1 : 4)
      buckets[index][1]+=weight
    end

    def suppression(u)
      shots=(@incoming_fire[u.id] || []).sum { |v| v && v[0]>@tick-12 ? v[1] : 0 }
      ((shots-24)/48.0).clamp(0,1)*0.3
    end

    def platform_accuracy(u,passenger:true)
      base=passenger && u.kind==:air_transport ? 0.5 : 1.0
      base*(1-suppression(u))
    end

    def fire_profile(u)
      return if NONFLAMMABLE.include?(u.kind)
      if World::BUILDINGS.key?(u.kind)
        factor=FLAMMABLE.include?(u.kind) ? 1 : (RESISTANT.include?(u.kind) ? 4 : 2)
        [[3,6,12].map { |n| n*factor },[2.0,4.0,8.0].map { |n| n/factor }]
      elsif FleetRules::SHIPS.include?(u.kind) || %i[air_transport gunship catapult].include?(u.kind)
        [[3,6,12],[0.5,1.0,2.0]]
      end
    end

    def ignite(u,v)
      return unless FleetRules::ARCHERS.include?(u.kind) && @known[u.seat][:incendiary]
      profile=fire_profile(v)
      return unless profile
      f=(@fires[v.id]||={heat:0,level:0,next:@tick+12,killer:u.seat})
      f[:heat]=[f[:heat]+1,profile.first.last].min
      level=profile.first.count { |n| f[:heat]>=n }
      notice(v.seat,:fire,v.sector,v.kind) if level.positive? && f[:level].zero?
      f[:level]=level
      f[:next]=@tick+(equipped?(v,:fireproof) || equipped?(v,:air_fireproof) ? 6 : 12)
      f[:killer]=u.seat
    end

    def advance_fires
      @fires.keys.each do |id|
        u=@entities[id]; f=@fires[id]
        unless u
          @fires.delete(id); next
        end
        profile=fire_profile(u)
        unless profile
          @fires.delete(id); next
        end
        protected=equipped?(u,:fireproof) || equipped?(u,:air_fireproof)
        if f[:level].positive?
          record_sector_exchange(f[:killer],u.sector,u.seat,u.sector,incoming:false)
          u.hp-=profile.last[f[:level]-1]*(protected ? 0.5 : 1)/4.0
          fire_panic(u) if f[:level]==3
          if u.hp<=0
            kill(u,killer:f[:killer]); next
          end
        end
        if @tick>=f[:next]
          f[:level]-=1
          if f[:level]<=0
            @fires.delete(id); next
          end
          f[:heat]=profile.first[f[:level]-1]
          f[:next]=@tick+(protected ? 6 : 12)
        end
      end
      @incoming_fire.delete_if { |id,b| !@entities.key?(id) || b.compact.all? { |v| v[0]<=@tick-12 } }
    end
  end
end
