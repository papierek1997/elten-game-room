# frozen_string_literal: true
require_relative 'scouting'
require_relative 'search_formation'
module GameRoomPowerEmpires
  module SearchOrders
    include SearchFormation
    private
    def search_order(seat,units,target)
      return :unavailable if @legacy_strategy_rules
      return :invalid unless target.nil?
      return :selection unless units.all? { |u| World::TROOPS.key?(u.kind) && !u.aboard }
      media=units.map(&:medium).uniq
      return :route if media.include?(:water) && media.include?(:land)
      if !@legacy_order_rules
        meeting=units.min_by(&:id).sector
        return :route unless units.all? { |u| map.next_step(u.sector,meeting,u.medium,@teams[seat]) }
      end
      units.each { |u| set_order(u,nil) }
      @searches||={}; @search_members||={}; @search_identity=(@search_identity || 0)+1
      leader=units.min_by(&:id)
      op={id:@search_identity,seat:seat,ids:units.map(&:id),medium:media.include?(:land) ? :land : media.first,
        chart:Scouting.new(map.width,map.height),visited:{},failed:{},contacts:{},trail:[],
        phase: :gather,at:leader.sector,goal:leader.sector,direction:[0,-1],notices:{}}
      @searches[op[:id]]=op
      prepare_search_ranks(op,units)
      units.each do |u|
        u.order=[:search,op[:id]]
        @search_members[u.id]=op[:id]
      end
      :ok
    end

    def repeat_search_order(units,value)
      return :invalid unless [true,false].include?(value)
      return :selection unless units.all? { |u| World::TROOPS.key?(u.kind) }
      @repeat_search||={}
      units.each { |u| value ? @repeat_search[u.id]=true : @repeat_search.delete(u.id) }
      :ok
    end

    def detach_search(u)
      id=@search_members&.delete(u.id)
      return unless id && (op=@searches[id])
      op[:ids].delete(u.id)
      @searches.delete(id) if op[:ids].empty?
    end

    def advance_searches
      return unless @searches && (@tick%4).zero?
      @searches.values.each do |op|
        units=op[:ids].filter_map { |id| @entities[id] }
        if units.empty?
          @searches.delete(op[:id]); next
        end
        update_search_intelligence(op,units)
        search_transition(op,units)
      end
    end

    def update_search_intelligence(op,units)
      seat=op[:seat]; chart=op[:chart]
      visible_sectors(seat).each do |s|
        chart.observe(s,survey(seat,s),@tick)
        op[:contacts][s]=@sites[s].each_value.select { |u|
          !allied?(seat,u.seat) && !abandoned?(u) && !u.aboard && perceived?(seat,u)
        }.map { |u| search_force_row(u) }
      end
      chart.begin_turn(units.map { |u| roster_row(u) },@tick)
      prepare_search_ranks(op,units)
    end

    # Remember the firing position at sighting time, including the height
    # of a tower for its occupants. Never consult a hidden unit's new position.
    def search_force_row(u,platform=u)
      [u.kind,u.hp,maximum_health(u),@equipment[u.id]&.keys || [],u.wings_folded,u.dragon_stage,
        map.height_at(platform.sector),firing_height(u,platform)]
    end

    def search_power(rows,against)
      effectiveness={}
      rows.sum do |kind,hp,max,_equipment,folded,stage,ground,height|
        weapon=kind==:dragon ? @dragon_attacks[stage || 0][folded ? 1 : 0] : @weapons[kind]
        next 0.0 unless weapon
        key=[kind,folded,stage,ground,height]
        effective=effectiveness[key] ||= (against.empty? ? 1.0 : against.sum do |target,_,_,armor,on_foot,_,base,level|
          air=!on_foot && World::TROOPS[target]&.last==:air
          next 0.0 if air && !weapon.air
          factor=1.0
          if %i[archer skeleton guard].include?(kind)
            next 0.0 if armor.include?(:hull)
            factor=0.2 if World::BUILDINGS.key?(target)
          end
          if height && level && weapon.max>=@two_metres
            factor*=0.5 if uphill_shot?(ground,height,base,level,air)
            # Estimate the extra opportunity to fire by the ratio of
            # effective range to flat range, without rolling a hit.
            factor*=1.0+@extra_reach[height-level].to_f/weapon.max if weapon.ballistic && height>level
          end
          factor
        end/against.size)
        Math.sqrt(max)*weapon.power*4/weapon.period*[hp/max.to_f,1].min*effective
      end
    end

    def search_transition(op,units)
      local=(units.map(&:sector)+[op[:goal]]).uniq
      foes=local.flat_map { |s| op[:contacts].fetch(s,[]) }
      own=units.map { |u| search_force_row(u) }
      power=search_power(own,foes); threat=search_power(foes,own)
      unless foes.empty? || op[:phase]==:retreat
        local.each do |s|
          next if op[:contacts].fetch(s,[]).empty? || op[:notices][s]
          notice(op[:seat],:search_contact,s,nil); op[:notices][s]=true
        end
        if power.zero? || power<threat || op[:peak] && power<op[:peak]*0.55
          local.each { |s| op[:failed][s]=[search_power(own,[]),search_power(op[:contacts].fetch(s,[]),own)] unless op[:contacts].fetch(s,[]).empty? }
          return retreat_search(op,units)
        end
        op[:combat_sector]=local.find { |s| !op[:contacts].fetch(s,[]).empty? }
        op[:phase]=:fight; op[:peak]=[op[:peak].to_f,power].max
        return
      end
      if op[:phase]==:fight
        op[:phase]=:rest; op[:until]=@tick+32; op[:goal]=units.min_by(&:id).sector
        op[:peak]=nil; op[:notices].clear
      end
      return if op[:phase]==:rest && @tick<op[:until]
      return if release_cut_off(op,units)
      return unless search_assembled?(op,units)
      op[:at]=op[:goal]
      op[:trail]<<op[:at] unless op[:trail].last==op[:at]
      op[:trail].shift if op[:trail].size>map.width*map.height
      op[:visited][op[:at]]=true
      choose_search_destination(op,units,own,search_power(own,[]))
    end

    # Nobody waits for a member whose way to the group has closed.
    def release_cut_off(op,units)
      return if @legacy_order_rules
      lost=units.reject { |u| map.next_step(u.sector,op[:goal],u.medium,@teams[u.seat]) }
      lost.each { |u| close_order(u) }
      lost.any?
    end

    def retreat_search(op,units)
      goal=op[:trail].reverse.find { |s| op[:contacts].fetch(s,[]).empty? && units.any? { |u| u.sector!=s } }
      goal||=op[:chart].travelled_avoiding(op[:medium],units.first.sector,op[:failed].keys).keys.find { |s|
        !units.any? { |u| u.sector==s } && op[:contacts].fetch(s,[]).empty? }
      unless goal
        search_wait(op); return
      end
      op[:phase]=:retreat; set_search_goal(op,goal,from:units.first.sector)
    end

    def choose_search_destination(op,units,own,power)
      op[:failed].delete_if do |s,(old_power,old_threat)|
        power>old_power*1.3 || visible?(op[:seat],s) && search_power(op[:contacts].fetch(s,[]),own)<old_threat*0.7
      end
      routes=op[:chart].travelled_avoiding(op[:medium],op[:at],op[:failed].keys)
      goal=routes.keys.reject { |s| op[:visited][s] }.min_by { |s| [routes[s],s] }
      unless goal
        return search_wait(op) unless op[:failed].empty?
        notice(op[:seat],:search_complete,op[:at],nil)
        if units.any? { |u| @repeat_search&.[](u.id) }
          op[:visited]={op[:at]=>true}; op[:phase]=:rest; op[:until]=@tick+32
        else
          units.each { |u| set_order(u,nil) }
        end
        return
      end
      # Use only charted edges and a single next sector. This prevents a live
      # route tree from secretly choosing a shortcut through unexplored danger.
      parents={op[:at]=>nil}; queue=[op[:at]]
      queue.each do |s|
        break if parents.key?(goal)
        edges=op[:medium]==:land ? Array(op[:chart].exits[s]) : op[:chart].adjacent(s)
        edges.each { |n| next if parents.key?(n) || !routes.key?(n); parents[n]=s; queue<<n }
      end
      return search_wait(op) unless parents.key?(goal)
      goal=parents[goal] while parents[goal] && parents[goal]!=op[:at]
      op[:phase]=:march; set_search_goal(op,goal)
    end

    def set_search_goal(op,goal,from:op[:at])
      op[:direction]=[goal%map.width-from%map.width,goal/map.width-from/map.width].map { |v| v<=>0 }
      op[:goal]=goal
      op[:waiting_notice]=false
    end

    def search_wait(op)
      notice(op[:seat],:search_blocked,op[:at],nil) unless op[:waiting_notice]
      op[:waiting_notice]=true; op[:phase]=:waiting
    end
  end
end
