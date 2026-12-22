# frozen_string_literal: true

module GameRoomPowerEmpires
  module MagicProtection
    def legacy_magic_rules!
      raise ArgumentError, 'magic rules already in use' unless @tick.zero?
      @legacy_magic_rules=true
      @forbidden.each { |list| %i[rune_circle magic_protection a_magic_protection].each { |k| list[k]=true } }
    end

    private

    def rune_builder_present?(seat,sector)
      @sites[sector].each_value.any? { |u| u.seat==seat && !u.aboard && MagicRules::KEEPERS.include?(u.kind) }
    end

    def refresh_rune(u)
      return unless u.kind==:rune_circle
      @active_runes||={}
      if !u.unfinished && !abandoned?(u) && @entities.key?(u.id) && @passengers[u.id]&.any?
        (@active_runes[u.sector]||={})[u.id]=u
      else
        @active_runes[u.sector]&.delete(u.id)
        @active_runes.delete(u.sector) if @active_runes[u.sector]&.empty?
      end
      @protection_cache=nil
    end

    def leave_rune(unit,carrier)
      return unless carrier.kind==:rune_circle
      unit.mana=0
      unit.mana_tick=@tick
    end

    def cast_magic_protection(seat,target,point,radius)
      @magic_shields||={}
      affected=false
      around_point(target,point,radius) do |s,dist|
        @sites[s].each_value do |u|
          next unless World::TROOPS.key?(u.kind) && allied?(u.seat,seat) && dist.call(u.plot)<=radius**2
          @magic_shields[u.id]=@tick+80
          affected=true
        end
      end
      @protection_cache=nil if affected
      affected
    end

    def magic_protection(u)
      return 0 if @legacy_magic_rules
      personal=@magic_shields&.fetch(u.id,0).to_i>@tick ? 50 : 0
      return personal if !@active_runes || @active_runes.empty?
      if !@protection_cache || @protection_cache_tick!=@tick
        @protection_cache={}; @protection_cache_tick=@tick
      end
      key=[u.sector,u.plot,u.seat,personal]
      cached=@protection_cache[u.id]
      return cached.last if cached && cached.first==key
      result=begin
        count=0; radius=metres(12)
        around_point(u.sector,u.plot,radius) do |s,dist|
          next if count>=4
          @active_runes[s]&.each_value do |source|
            count+=1 if allied?(source.seat,u.seat) && dist.call(source.plot)<=radius**2
            break if count>=4
          end
        end
        [personal,MagicRules::PROTECTION[count]].max
      end
      @protection_cache[u.id]=[key,result]
      result
    end

    def protected_magic_damage(u,damage)
      damage*(100-magic_protection(u))/100.0
    end

    def forget_magic_unit(u)
      @magic_shields&.delete(u.id)
      if @active_runes&.[](u.sector)&.delete(u.id)
        @active_runes.delete(u.sector) if @active_runes[u.sector].empty?
      end
      @protection_cache=nil
    end
  end
end
