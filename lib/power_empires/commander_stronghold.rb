# frozen_string_literal: true
module GameRoomPowerEmpires
  # Some maps also demand the defeat of a neutral army. While a rival lives,
  # a guard that strong is left alone (see pursuable?). Afterwards it is the
  # only goal left: stop feeding scouts and patrols into it, save up, muster
  # at home and strike with one large force. Damage to a neutral camp lasts,
  # so every wave is planned against what the previous one left standing.
  # Since strategy 15 marches also walk around such a camp while a rival
  # lives, wherever another way is known. A contest may take longer; feeding
  # both armies to the neutrals decided nothing at all.
  module CommanderStronghold
    # Catapults outrange every ground defender. On JS11 sixteen of them
    # arriving together destroy all eighty ground troops of the camp.
    DEFENDERS_PER_CATAPULT=5
    STORM_TECH=%i[longbows shafts incendiary].freeze
    # Extra town halls allowed once the gold near the existing ones is gone.
    STORM_EXPANSIONS=6
    STORM_TIMBER=100
    # Ticks to wait for stragglers at the rallying point.
    RALLY_WAIT=600
    # A neutral army of this size is walked around, not just left alone.
    STRONG_CAMP=20
    private
    # The camp's square and those its missiles cover. Shortest routes on an
    # open map lead straight through a camp in the middle, so every patrol
    # sent past it was lost. Our own settlements are never given up.
    def mark_camp_zone(turn)
      @camp_zone=nil
      @detours={}
      return unless @neutral_goal || @strategy>=15
      force=nil
      @enemy.each do |s,e|
        next unless e[6]==false
        unless @stronghold && !storm_needs(s).empty?
          defenders=@contact_counts.fetch(s,{}).sum { |kind,n| World::TROOPS.key?(kind) ? n : 0 }
          next if defenders<STRONG_CAMP
          force||=force_power(turn.units.select { |u| World::TROOPS.key?(u[1]) && !World::WORKERS.include?(u[1]) })
          next if hostile_power(s)<=force*2
        end
        x,y=s%@seat.width,s/@seat.width
        ([y-1,0].max..[y+1,@seat.height-1].min).each do |yy|
          ([x-1,0].max..[x+1,@seat.width-1].min).each { |xx| (@camp_zone||={})[yy*@seat.width+xx]=s }
        end
      end
      turn.units.each { |u| @camp_zone.delete(u[2]) if World::BUILDINGS.key?(u[1]) } if @camp_zone
    end

    # A town hall next to the camp draws the haulers of every deposit around
    # it into the camp's fire, or makes those deposits unusable.
    def beside_camp?(s)
      @camp_zone && @camp_zone.each_value.any? { |camp| distance(s,camp)<=3 }
    end

    def shunned_camp?(s)
      @camp_zone && @enemy.dig(s,6)==false && @camp_zone.value?(s)
    end

    # The square to order a group to, so that the engine's shortest route
    # stays out of the zone. Without a safe way the march takes the usual road
    # while a rival lives; later nil keeps it at home. A rival inside the zone
    # is still a legitimate goal.
    def safe_leg(medium,from,goal)
      return goal if !@camp_zone || from==goal || @enemy.dig(goal,6)
      return goal if @chart.route_sectors(medium,from,goal).none? { |s| s!=from && @camp_zone.key?(s) }
      path=(@detours[[medium,from,goal]]||=[safe_path(medium,from,goal)]).first
      return (goal unless @neutral_goal) unless path
      path.reverse_each.find { |s| @chart.route_sectors(medium,from,s).none? { |v| v!=from && @camp_zone.key?(v) } }
    end

    def safe_path(medium,from,goal)
      steps=@chart.travelled_avoiding(medium,goal,@camp_zone.keys-[from])
      return unless steps.key?(from)
      path=[]
      at=from
      until at==goal
        # Passages can be one-way: only follow known exits.
        at=@chart.neighbours(medium,at).select { |s| steps[s] && steps[s]<steps[at] }.min_by { |s| [steps[s],s] }
        return unless at
        path<<at
      end
      path
    end

    def plan_stronghold(turn)
      @stronghold=nil
      return unless @neutral_goal && turn.base && !turn.orcs
      camps=@enemy.keys.select { |s| turn.island.key?(s) && !storm_needs(s).empty? }
      target=camps.min_by { |s| [turn.island[s],s] }
      return @storm=nil unless target
      @stronghold={target:target,needs:storm_needs(target)}
    end

    # What the wave consists of: siege engines against ground troops, then
    # gunships against the flyers that catapults cannot reach. One each is
    # enough for dragons that keep growing; triple the archers is not.
    # Archers are only the fallback without a workshop. An undefended
    # building needs no wave; ordinary expeditions finish it.
    def storm_needs(s)
      ground=flyers=0
      @contact_counts.fetch(s,{}).each do |kind,n|
        next if World::WORKERS.include?(kind)
        case World::TROOPS[kind]&.last
        when :land then ground+=n
        when :air then flyers+=n
        end
      end
      if ground.positive? then {catapult:[(ground/DEFENDERS_PER_CATAPULT.to_f).ceil,2].max}
      elsif flyers.positive?
        @seat.can_train?(:gunship) ? {gunship:[flyers,4].max} : {archer:[flyers*3,4].max}
      else {} end
    end

    def storm_wants?(turn,kind)
      wanted=@stronghold[:needs][kind]
      wanted && turn.army.count { |u| u[1]==kind && !storming?(u) }<wanted
    end

    def storming?(u); @storm&.fetch(:ids)&.key?(u[0]); end

    def storm_building(turn)
      return if @stronghold[:needs].key?(:archer)
      %i[forge workshop].find { |kind| !turn.kinds.key?(kind) }
    end

    def research_for_storm(turn)
      turn.saving=false
      return unless @stronghold[:needs].key?(:archer)
      STORM_TECH.each do |tech|
        next unless turn.tech[:available].include?(tech) && !turn.tech[:known].include?(tech)
        lab=turn.units.find { |u| u[1]==Development::TECH.fetch(tech).first && !u[4] && !u[5] }
        @seat.order(:research,[lab[0]],tech) if lab
      end
    end

    def storm_researched?(turn)
      !@stronghold[:needs].key?(:archer) ||
        STORM_TECH.all? { |tech| turn.tech[:known].include?(tech) || !turn.tech[:available].include?(tech) &&
          turn.tech[:researching].none? { |_,(kind,_)| kind==tech } }
    end

    # Home defenders were already taken out of the army.
    def storm_stronghold(turn,army)
      target=@stronghold[:target]
      living=army.to_h { |u| [u[0],u] }
      @storm=nil if @storm && (@storm[:target]!=target || @storm[:ids].keys.none? { |id| living.key?(id) })
      reserve=army.reject { |u| storming?(u) }
      ready=reserve.select { |u| u[2]==turn.home }
      if !@storm && storm_ready?(turn,ready)
        group=ready.select { |u| storm_fit?(u) }
        @storm={target:target,ids:group.to_h { |u| [u[0],true] },rally:rally_point(turn,target),since:turn.tick}
      end
      attackers,waiting=army.partition { |u| storming?(u) }
      lead_storm(turn,attackers) unless attackers.empty?
      retreat_to(waiting.reject { |u| u[2]==turn.home },turn.home)
    end

    # Gather again just outside the camp's reach. A force coming straight
    # from home arrives strung out and stacked on one path, where area fire
    # kills it piecemeal: twenty gunships won or lost by this alone.
    def lead_storm(turn,attackers)
      target,rally=@storm.values_at(:target,:rally)
      @storm[:strike]||=!rally || attackers.all? { |u| u[2]==rally && u[5].nil? } || turn.tick-@storm[:since]>=RALLY_WAIT+240*turn.island.fetch(rally,0)/4
      return muster_storm(attackers.reject { |u| u[2]==rally },rally) unless @storm[:strike]
      attackers.reject { |u| u[2]==target || u[5]==[:advance,target] }.each_slice(64) do |batch|
        @seat.order(:advance,batch.map(&:first),target)
      end
    end

    # Unlike a retreat, an ordinary move ends with the group spread out over
    # the square, so one blast no longer hits everybody.
    def muster_storm(units,rally)
      units.group_by { |u| safe_leg(World::TROOPS[u[1]].last,u[2],rally) || rally }.each do |leg,group|
        group.reject { |u| u[5]==[:move,leg] }.each_slice(64) { |batch| @seat.order(:move,batch.map(&:first),leg) }
      end
    end

    def rally_point(turn,target)
      return if distance(turn.home,target)<=3
      turn.island.keys.select do |s|
        distance(s,target)==3 && @chart.land?(s) && !@enemy.key?(s) && !@camp_zone&.key?(s) && safe_leg(:land,turn.home,s)
      end.min_by { |s| [distance(s,turn.home),turn.island[s],s] }
    end

    # Siege engines cannot reach flyers, and gunships are kept for them.
    def storm_fit?(u)
      return u[1]!=:gunship if @stronghold[:needs].key?(:catapult)
      @seat.tree.list(u[1],'target_types').include?('air')
    end

    def storm_ready?(turn,ready)
      count=@stronghold[:needs].sum { |kind,n| [ready.count { |u| u[1]==kind },n].min }
      return true if count>=@stronghold[:needs].values.sum && storm_researched?(turn)
      # With no gold left to earn, waiting cannot make the force stronger.
      count.positive? && turn.exhausted
    end
  end
end
