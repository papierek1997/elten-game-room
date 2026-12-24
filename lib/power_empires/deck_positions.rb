# frozen_string_literal: true
module GameRoomPowerEmpires
  module DeckPositions
    private
    def deck_equipped?(u)
      FleetRules::TRANSPORTS.include?(u.kind) && (equipped?(u,:deck_positions) || equipped?(u,:air_positions))
    end

    def deck_passengers(u)
      (@passengers[u.id] || {}).keys.filter_map { |id| v=@entities[id]; v if v && (FleetRules::ARCHERS+FleetRules::CASTERS).include?(v.kind) }
    end

    def set_deck_mode(units,mode)
      return :invalid unless FleetRules::MODES.include?(mode)
      eligible=units.select { |u| deck_equipped?(u) }
      return :unavailable if eligible.empty?
      eligible.each do |u|
        @deck_modes[u.id]=mode
        refresh_deck(u)
      end
      :ok
    end

    def assign_deck_position(units,target)
      return :invalid unless units.one? && target.is_a?(Array) && target.size==2 && [0,1].include?(target[0])
      u=units.first
      return :unavailable unless deck_equipped?(u) && !@deck_casts.key?(u.id)
      passenger=deck_passengers(u).find { |v| v.id==target[1] }
      return :passengers unless passenger && mode_allows?(u,passenger)
      slots=(@deck_slots[u.id]||=Array.new(2))
      return :unavailable if slots.any? { |s| s && s[0]==passenger.id }
      slots[target[0]]=[passenger.id,@tick+12]
      :ok
    end

    def mode_allows?(u,v)
      mode=@deck_modes.fetch(u.id,:default)
      mode!=:archers && mode!=:magic || (mode==:archers ? FleetRules::ARCHERS : FleetRules::CASTERS).include?(v.kind)
    end

    def refresh_deck(u)
      return unless deck_equipped?(u)
      passengers=deck_passengers(u)
      slots=(@deck_slots[u.id]||=Array.new(2))
      cast=@deck_casts[u.id]
      chosen=[]
      slots.each_with_index do |slot,i|
        v=passengers.find { |p| slot && p.id==slot[0] }
        forced=cast && cast[:slot]==i && passengers.find { |p| p.id==cast[:caster] }
        kind=nil
        if @deck_modes[u.id]==:mixed
          first=i.zero? ? v : @entities[chosen.first]
          archer=first ? FleetRules::ARCHERS.include?(first.kind) : true
          archer=!archer unless i.zero?
          kind=archer ? FleetRules::ARCHERS : FleetRules::CASTERS
        end
        candidates=passengers.reject { |p| chosen.include?(p.id) }.select { |p| mode_allows?(u,p) }
        candidates.reject! { |p| p.id==cast[:caster] } if cast && cast[:slot]!=i
        preferred=kind && candidates.select { |p| kind.include?(p.kind) }
        candidates=preferred unless !preferred || preferred.empty?
        pick=forced || (v if candidates.include?(v)) || candidates.first
        if pick
          chosen<<pick.id
          slots[i]=[pick.id,@tick+12] unless slot && slot[0]==pick.id
        else
          slots[i]=nil
        end
      end
    end

    def passenger_can_fire?(u,platform)
      return false if platform.kind==:rune_circle || platform.kind==:submarine
      return true unless FleetRules::TRANSPORTS.include?(platform.kind)
      return false unless deck_equipped?(platform) && !@refits.dig(platform.id,:active) && !@panic.key?(platform.id)
      (@deck_slots[platform.id] || []).any? { |slot| slot && slot[0]==u.id && slot[1]<=@tick }
    end

    def advance_decks
      @passengers.each_key { |id| refresh_deck(@entities.fetch(id)) }
      @deck_casts.keys.each { |id| advance_deck_cast(@entities[id]) if @entities[id] }
    end
  end
end
