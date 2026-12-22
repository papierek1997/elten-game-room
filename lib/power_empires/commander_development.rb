# frozen_string_literal: true
module GameRoomPowerEmpires
  module CommanderDevelopment
    FORTIFICATIONS=%i[watchpost guard cannon_tower earthwork wall massive_wall gate massive_gate].freeze
    private
    def develop_army(turn)
      turn.saving=false
      return if (@level==:easy && (@strategy<3 || turn.tick<960)) || !turn.base || turn.orcs || turn.workers.size<2
      blocked=turn.island.keys.flat_map { |s| Array(@chart.blocked_exits[s]) }
      turn.siege_front=@enemy.any? { |s,entry| (turn.island.key?(s) || blocked.include?(s)) && entry[5].to_i.positive? }
      force=turn.units.count { |u| !World::WORKERS.include?(u[1]) && World::TROOPS[u[1]]&.[](1).to_f.positive? }
      return if force<3
      if turn.siege_front && !turn.isolated && !turn.sea_plan
        turn.development_build=[:forge,:workshop].find { |kind| !turn.kinds.key?(kind) }
        if turn.development_build
          return save_for_development(turn,[:build,turn.development_build],World::BUILDINGS.fetch(turn.development_build).first(2))
        elsif turn.kinds.fetch(:catapult,0).zero? && @seat.can_train?(:catapult)
          turn.development_recruit=:catapult
          return save_for_development(turn,[:train,:catapult],Training::UNITS.fetch(:catapult).first(2))
        end
      end
      wishes=[]
      if @strategy>=3 && @contact_counts.values.any? { |h| h.keys.any? { |k| FleetRules::SHIPS.include?(k) } }
        wishes.concat(%i[shafts incendiary])
      end
      # On an island, a stronger home garrison still cannot cross the gap.
      # Spend on passage first; resume land upgrades once a carrier is available.
      crossing=(turn.isolated || turn.sea_plan) && !turn.home_threat &&
        turn.kinds.fetch(:boat,0)+turn.kinds.fetch(:air_transport,0)==0
      unless crossing
        wishes.concat(%i[shafts incendiary longbows leathers]) if turn.kinds.fetch(:archer,0)+turn.kinds.fetch(:dark_archer,0)>=2
        wishes.concat(%i[steel mail]) if turn.kinds.fetch(:infantry,0)+turn.kinds.fetch(:rider,0)>=3
      end
      wishes.concat(%i[hull fireproof]) if FleetRules::SHIPS.sum { |k| turn.kinds.fetch(k,0) }>=2
      wishes.concat(%i[air_hull air_fireproof air_positions]) if turn.kinds.fetch(:air_transport,0)>=2
      wishes.each do |tech|
        next unless turn.tech[:available].include?(tech) && !turn.tech[:known].include?(tech)
        lab,gold,wood=Development::TECH.fetch(tech)
        building=turn.units.find { |u| u[1]==lab && !u[4] && !u[5] }
        next unless building
        if turn.economy[:gold]>=gold+4 && turn.economy[:wood]>=wood
          @development_goal=nil if @seat.order(:research,[building[0]],tech)==:ok
        else
          save_for_development(turn,[:research,tech],[gold+4,wood])
        end
        return
      end
      @development_goal=nil
    end

    # Stop only automatic military repetition, never paid recruits, worker
    # recovery or emergency defence. A failed investment cannot freeze the AI.
    def save_for_development(turn,goal,cost)
      return if turn.economy[:gold]>=cost[0] && turn.economy[:wood]>=cost[1]
      return if turn.home_threat
      return if turn.tick<(@development_retry || 0)
      @development_goal=[goal,turn.tick] unless @development_goal&.first==goal
      if turn.tick-@development_goal.last>=480
        @development_retry=turn.tick+240
        @development_goal=nil
        return
      end
      turn.saving=true
    end

    def recruit_storm(turn)
      kind=%i[catapult gunship].find { |k| @seat.can_train?(k) && storm_wants?(turn,k) }
      # A town hall costs less than one engine and shortens every later haul.
      kind=nil if !expansion_funded?(turn) && expansion_candidate(turn)
      turn.units.each { |u| production(u[0],kind) if u[1]==:workshop && !u[4] }
    end

    def recruit_siege(turn)
      return recruit_storm(turn) if @stronghold
      return if turn.orcs || turn.flight
      turn.units.select { |u| u[1]==:workshop && !u[4] }.each do |shop|
        siege=turn.army.count { |u| u[1]==:catapult }
        wanted=siege<2 && @seat.can_train?(:catapult) && (!turn.saving || turn.development_recruit==:catapult)
        wanted=false if turn.air_blockade && !turn.siege_front
        production(shop[0],wanted ? :catapult : nil)
      end
    end
  end
end
