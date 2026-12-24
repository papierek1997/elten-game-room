# frozen_string_literal: true
module GameRoomPowerEmpires
  module CommanderDetection
    # A level-three fire burns for three 12-tick steps after the last hit.
    RECENT_CONTACT_TICKS=48
    private
    def recent_contact_in?(sector)
      @recent_contact.key?(sector)
    end

    def active_hostile_counts(sector,counts)
      hostile=counts.reject { |(owner,_),_| @seat.allied?(owner) }
      return hostile if @strategy<6
      @seat.objects(sector).each do |row|
        next unless row[0]==0 && row[9]==true
        key=[row[2],row[3]]
        hostile[key]-=1 if hostile.key?(key)
      end
      hostile.select { |_,n| n.positive? }
    end

    def plan_detection(turn)
      return if @strategy<6 || turn.orcs
      @unseen_pressure||={}
      @pressure_points||={}
      previous=@previous_health || {}
      # A ship set alight keeps burning after a visible fight in its own
      # sector. Neighbouring contacts do not explain damage: hidden archers
      # can shoot from beside a visible army.
      @recent_contact||={}
      @contact_counts.each { |s,types| @recent_contact[s]=turn.tick unless types.empty? }
      @recent_contact.delete_if { |_,at| turn.tick-at>RECENT_CONTACT_TICKS }
      turn.units.each do |u|
        old=previous[u[0]]
        if old && u[3]<old && !recent_contact_in?(u[2])
          @unseen_pressure[u[2]]=turn.tick
          @pressure_points[u[2]]=@seat.owned_point(u[0]) if @strategy>=11
        end
      end
      @previous_health=turn.units.to_h { |u| [u[0],u[3]] }
      @unseen_pressure.delete_if { |_,at| turn.tick-at>1200 }
      @pressure_points.keep_if { |s,_| @unseen_pressure.key?(s) }
      seen_dark=@contact_counts.select { |_,types| types.key?(:dark_archer) }.keys
      goals=(seen_dark+@unseen_pressure.keys).uniq
      goals.select! { |s| @chart.air?(s) } if @strategy>=11
      @detector_ids={}
      return if goals.empty? || @level==:easy && turn.tick<960
      # Transport comes first: never send the only carriers hunting for a
      # hidden attacker while troops wait to be brought back into the war.
      return if @strategy>=13 && turn.units.any? { |u| field_unit?(u) && stranded?(u) }
      carriers=turn.units.select { |u| u[1]==:air_transport && field_unit?(u) && !shuttle_carrier?(u) &&
        !turn.units.any? { |r| r[5]==[:aboard,u[0]] || r[5]==[:embark,u[0]] } }.sort_by(&:first)
      if carriers.empty?
        build=%i[forge workshop].find { |kind| !turn.kinds.key?(kind) }
        if build
          turn.development_build||=build
        elsif @seat.can_train?(:air_transport)
          lab=turn.units.find { |u| u[1]==:workshop && !u[4] && !u[5] }
          @seat.order(:train_once,[lab[0]],:air_transport) if lab
        end
        return
      end
      carriers.first(@level==:hard ? 2 : 1).each do |u|
        @detector_ids[u[0]]=true
        threat=goals.min_by { |s| [distance(u[2],s),s] }
        if @strategy>=11
          # With short-range detection the middle of a neighbouring square
          # is too far. Cover the last known victim, never the hidden attacker.
          point=@pressure_points[threat]
          if point && u[2]==threat && @seat.owned_point(u[0])!=point
            @seat.order(:position,[u[0]],[threat,point]) unless u[5]==[:position,threat,point]
          elsif u[5]!=[:scout,threat]
            @seat.order(:scout,[u[0]],threat)
          end
          next
        end
        # Older journals used whole-sector detection from an adjacent sector.
        positions=([threat]+@chart.adjacent(threat)).select { |s| @chart.seen.key?(s) }
        goal=positions.min_by { |s| [hostile_power(s,:air),turn.units.any? { |v| v[2]==s && v[0]!=u[0] } ? 0 : 1,distance(u[2],s),s] }
        @seat.order(:scout,[u[0]],goal) if goal && u[5]!=[:scout,goal]
      end
    end
  end
end
