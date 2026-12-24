# frozen_string_literal: true

module GameRoomPowerEmpires
  # Local skirmish objectives live in the simulation. The project keeps only
  # stable army numbers, sector indices and parameters, never live units.
  module NeutralClaims
    Rule=Struct.new(:seat,:number,:mode,:value,:required,:progress,:held_since,:holder)

    def available_claims
      return [] unless @entry_claims
      @entry_claims.flat_map do |s,rules|
        rules.filter_map do |r|
          next if @owned[r.seat].empty?
          row=[s,r.number]
          row.concat([r.mode,r.value,r.progress,r.mode=='hold' ? r.value : r.required]) if r.mode
          row
        end
      end
    end

    private

    def prepare_entry_claims(board,seed)
      @claim_random=Random.new(seed)
      @claim_presence={}
      @entry_claims=board.entry_claims.transform_values do |rows|
        rows.map do |offset,number,mode,value|
          rule=Rule.new(@public_seats+offset,number,mode,value,nil,0)
          if mode && !%w[hold power].include?(mode)
            ids=if mode=='building'
              [@claim_buildings&.[](value)].compact.select { |id| @owned[rule.seat].key?(id) }
            else
              kinds=mode.start_with?('troops_') ? World::TROOPS : World::BUILDINGS
              @owned[rule.seat].each_value.filter_map { |u| u.id if kinds.key?(u.kind) }
            end
            rule.required=if mode=='building'
              1
            elsif mode.end_with?('_count')
              value
            else
              (ids.size*value+99)/100
            end
            ids.each { |id| (@claim_watch||={})[id]=rule }
          end
          rule
        end
      end
      # Holding measures continuous presence, while first-entry and
      # threshold races still require a real arrival, even on the same tile.
      @entry_claims.each do |s,rules|
        next unless rules.any? { |rule| rule.mode=='hold' }
        @claim_presence[s]={}
        present=claim_units(s).group_by(&:seat)
        rules.each { |rule| claim_candidates(s,rule,{},present) if rule.mode=='hold' }
      end
    end

    def claim_units(s)
      @sites[s].each_value.select do |u|
        u.seat<@public_seats && World::TROOPS.key?(u.kind) && !u.aboard &&
          !@withdrawn[u.seat] && !@scripts.eliminated?(u.seat)
      end
    end

    # A soldier counts once, even if converted and then killed. A captured
    # building remains a target until somebody actually destroys it.
    def claim_casualty(u,converted:false)
      rule=@claim_watch[u.id]
      return unless rule && (!converted || rule.mode.start_with?('troops_'))
      @claim_watch.delete(u.id)
      rule.progress+=1
    end

    def track_claim_entry(unit,sector)
      return unless @entry_claims.key?(sector) && unit.seat<@public_seats && World::TROOPS.key?(unit.kind)
      (@claim_arrivals||={})[unit.id]=[unit.seat,sector]
    end

    def resolve_entry_claims
      @claim_arrivals&.each do |id,(seat,s)|
        u=@owned[seat][id]
        next unless u && u.sector==s && !u.aboard && !@withdrawn[seat] && !@scripts.eliminated?(seat)
        (@claim_presence[s]||={})[seat]||=@tick
      end
      @claim_arrivals=nil
      awards=[]
      # Only tracked arrivals and hold objectives need local presence checks.
      @claim_presence.delete_if do |s,arrivals|
        present=claim_units(s).group_by(&:seat)
        arrivals.delete_if { |seat,_| !present.key?(seat) || @withdrawn[seat] || @scripts.eliminated?(seat) }
        draws={}
        rules=@entry_claims.fetch(s)
        rules.delete_if do |r|
          next true if @owned[r.seat].empty?
          candidates=claim_candidates(s,r,arrivals,present)
          next false if candidates.empty?
          first=candidates.values.min
          tied=candidates.keys.select { |seat| candidates[seat]==first }.sort
          winner=draws[tied] ||= tied.one? ? tied.first : tied[@claim_random.rand(tied.size)]
          awards<<[r,winner,s]
          true
        end
        @entry_claims.delete(s) if rules.empty?
        rules.empty? || (arrivals.empty? && rules.none? { |r| r.mode=='hold' })
      end
      awards.each { |rule,winner,s| transfer_neutral_army(rule.seat,winner,s,rule.number) }
      if @entry_claims.empty?
        @entry_claims=@claim_random=@claim_presence=@claim_watch=nil
      end
    end

    def claim_candidates(s,rule,arrivals,present)
      case rule.mode
      when nil then arrivals
      when 'hold'
        if present.one?
          if rule.holder!=present.keys.first
            rule.holder=present.keys.first
            rule.held_since=@tick
          end
          rule.progress=(@tick-rule.held_since)/4
          return {rule.holder=>rule.held_since} if rule.progress>=rule.value
        else
          rule.held_since=rule.holder=nil
          rule.progress=0
        end
        {}
      when 'power'
        return {} if arrivals.empty?
        defence=[]
        @sites[s].each_value do |u|
          next unless u.seat==rule.seat
          defence << search_force_row(u) if active_weapon(u)
          @passengers[u.id]&.each_key do |id|
            guard=@entities[id]
            defence << search_force_row(guard,u) if guard && active_weapon(guard) && passenger_can_fire?(guard,u)
          end
        end
        arrivals.select do |seat,_|
          force=present.fetch(seat).map { |u| search_force_row(u) }
          attack=search_power(force,defence)
          # Three identical archers must meet 150% against two. Discard
          # roundoff from the sums before testing the exact threshold.
          attack.positive? && (attack*100).round(8)>=(search_power(defence,force)*rule.value).round(8)
        end
      else
        rule.required.positive? && rule.progress>=rule.required ? arrivals : {}
      end
    end

    def transfer_neutral_army(from,to,place,number)
      members=@owned[from].values
      return if members.empty?
      members.each do |u|
        # Buildings transfer their occupants too. Count each original member
        # exactly once, without recording a kill or spending priest mana.
        @claim_watch&.delete(u.id)
        convert_entity(u,to,acquisition:false) unless u.seat==to
        record_unit_acquisition(to,u.kind,:converted)
      end
      notice(to,:army_claimed,place,number)
    end
  end
end
