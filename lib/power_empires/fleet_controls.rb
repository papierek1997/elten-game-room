# frozen_string_literal: true
module GameRoomPowerEmpires
  module FleetControls
    private
    def fleet_orders(rows,tech,context)
      return [] unless rows.one? && @seat.respond_to?(:fleet_status)
      id,kind=rows.first
      status=@seat.fleet_status(id)
      return [] unless status
      return [[:cancel_refit,nil,[id]]] if status[:refit]
      options=[]
      if kind==:submarine
        options<<[:surface,nil,[id]] if status[:depth]==:submerged
        if status[:depth]==:surfaced && !Submarines::LOCKED_ORDERS.include?(rows.first[5]&.first)
          options<<[:submerge,nil,[id]]
        end
      end
      if FleetRules::TRANSPORTS.include?(kind)
        flags=@seat.automation_flags(id) if @seat.respond_to?(:automation_flags)
        options<<[:mode_defensive,nil,[id]] unless flags && flags[2]==:defensive
        options<<[:mode_offensive,nil,[id]] if flags && flags[2]==:defensive
      end
      ((FleetRules.equipment(kind)&tech[:known])-status[:equipment]).each { |k| options<<[:refit,k,[id]] }
      return options unless (status[:equipment]&%i[deck_positions air_positions]).any?
      passengers=Array(context[:cargo][id])
      passengers.each do |r|
        eligible=case status[:mode]
          when :archers then FleetRules::ARCHERS.include?(r[1])
          when :magic then FleetRules::CASTERS.include?(r[1])
          else (FleetRules::ARCHERS+FleetRules::CASTERS).include?(r[1]) end
        next unless eligible || FleetRules::CASTERS.include?(r[1])
        if eligible && !status[:slots].compact.any? { |s| s[0]==r[0] }
          2.times { |slot| options<<[:deck_assign,[slot,r[0]],[id]] }
        end
        (tech[:spells]&DeckMagic::DECK_SPELLS).each do |spell|
          options<<[:deck_cast,[spell,@sector,@aim || Terrain::CENTER],[id]] if Development::MAGIC[spell].first==r[1]
        end
      end
      options.uniq
    end

    def append_deck_mode(merged,rows)
      return unless @seat.respond_to?(:fleet_status)
      candidates=rows.select do |r|
        state=@seat.fleet_status(r[0])
        state && (state[:equipment]&%i[deck_positions air_positions]).any?
      end
      return if candidates.empty?
      anchor=candidates.min_by { |r| [number(r),r[1].to_s,r[0]] }
      current=@seat.fleet_status(anchor[0])[:mode]
      next_mode=FleetRules::MODES[(FleetRules::MODES.index(current)+1)%4]
      merged[[:deck_mode,next_mode]]=candidates.map(&:first)
    end

    def research_pause_orders(factory,ids)
      return [] unless factory
      options=[]
      options<<[:cancel_job,:research,ids] if factory[:cancel_research]
      options<<[:pause_research,nil,ids] if factory[:research] && !factory[:paused_research]
      options<<[:resume_research,nil,ids] if factory[:paused_research] && !factory[:resuming]
      options<<[:cancel_job,:research,ids] if factory[:paused_research] && !factory[:cancel_research]
      options
    end

    def building_research_orders(id,kind,tech,factory)
      research_pause_orders(factory,[id])+research_options(id,kind,tech).map { |t| [:research,t,[id]] }
    end
  end
end
