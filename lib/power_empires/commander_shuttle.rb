# frozen_string_literal: true
module GameRoomPowerEmpires
  # Once the home island has no gold left to mine, an idle air transport, or
  # since strategy 15 a boat, carries a few workers to known gold elsewhere and shuttles their loads
  # home (see TransportShuttle). Shuttle vehicles and crews are reserved:
  # no airlift, scouting or detection duty, and no other worker jobs.
  module CommanderShuttle
    SHUTTLE_CREW=4
    private
    def shuttle_worker?(u); @shuttle_workers&.key?(u[0]); end
    def shuttle_carrier?(u); @shuttles&.key?(u[0]); end

    def plan_shuttles(turn,gold_jobs)
      return unless @strategy>=13
      @shuttles||={}; @shuttle_workers||={}
      live=turn.units.to_h { |u| [u[0],u] }
      @shuttles.select! { |id,_| live[id] }
      @shuttle_workers.select! { |w,c| live[w] && @shuttles.key?(c) }
      @shuttles.dup.each { |id,sector| tend_shuttle(turn,live[id],sector) }
      return unless gold_jobs.empty? && @shuttles.empty?
      start_shuttle(turn)
    end

    def tend_shuttle(turn,ship,sector)
      return if ship[5]&.first==:shuttle || ship[5]==[:board_wait]
      return if gather_boat_crew(turn,ship)
      crew=@shuttle_workers.select { |_,c| c==ship[0] }.keys
      aboard=turn.units.count { |u| u[5]==[:aboard,ship[0]] && World::WORKERS.include?(u[1]) }
      walking=turn.units.any? { |u| u[5]==[:embark,ship[0]] }
      if aboard.positive? && !walking && @deposits[sector]&.[](0).to_i.positive?
        result=@seat.order(:shuttle,[ship[0]],[sector,0])
        return if %i[ok busy].include?(result)
      end
      return if walking
      # The cycle has ended, or the deposit is gone: free vehicle and crew.
      @shuttles.delete(ship[0])
      crew.each { |id| @shuttle_workers.delete(id) }
    end

    def start_shuttle(turn)
      gold=@deposits.select { |s,d| d&.[](0).to_i.positive? && !turn.island.key?(s) && @chart.land?(s) &&
        !@enemy.key?(s) && mine_danger(s).zero? }.keys
      return if gold.empty?
      start_air_shuttle(turn,gold) || @strategy>=15 && start_boat_shuttle(turn,gold)
    end

    def start_air_shuttle(turn,gold)
      ship=turn.units.select { |u| u[1]==:air_transport && u[5].nil? && !@detector_ids&.key?(u[0]) &&
        turn.units.none? { |r| r[5]==[:aboard,u[0]] } }.min_by(&:first)
      return unless ship
      sky=@chart.travelled(:air,ship[2])
      sector=gold.select { |s| sky.key?(s) }.min_by { |s| [distance(turn.home,s),s] }
      return unless sector
      crew=shuttle_volunteers(turn)
      return if crew.empty?
      return unless @seat.order(:embark,crew.map(&:first),ship[0])==:ok
      reserve_shuttle(ship,sector,crew)
    end

    def reserve_shuttle(ship,sector,crew)
      @shuttles[ship[0]]=sector
      crew.each { |u| @shuttle_workers[u[0]]=ship[0] }
      true
    end

    def shuttle_volunteers(turn)
      spare=turn.workers.select { |u| u!=turn.builder && turn.island.key?(u[2]) && !%i[build repair repair_all embark aboard].include?(u[5]&.first) }
      room=[SHUTTLE_CREW,turn.workers.size-1].min
      return [] unless room.positive?
      spare.sort_by(&:first).first(room)
    end

    # Gold is known only across the water. A shipyard comes earlier in the
    # building tree than an air transport.
    def harbour_for_gold?(turn)
      return false unless @strategy>=15 && turn.base && !turn.orcs && turn.coast && turn.kinds.fetch(:air_transport,0).zero?
      return false if turn.island.each_key.any? { |s| @deposits[s]&.first.to_i.positive? }
      @deposits.any? { |s,d| d&.first.to_i.positive? && !turn.island.key?(s) && @chart.land?(s) && !@enemy.key?(s) }
    end

    # The crew walks to the shore while the boat sails to it.
    def start_boat_shuttle(turn,gold)
      ship=turn.units.select { |u| u[1]==:boat && !u[4] && u[5].nil? &&
        turn.units.none? { |r| r[5]==[:aboard,u[0]] || r[5]==[:embark,u[0]] } }.min_by(&:first)
      return unless ship
      water=@chart.travelled(:water,ship[2])
      landing=->(s) { @chart.low_shore?(s) && @chart.adjacent(s).any? { |sea| @chart.wet[sea] && water.key?(sea) } }
      sector=gold.select { |s| @chart.travelled(:land,s).each_key.any?(&landing) }.min_by { |s| [distance(turn.home,s),s] }
      shore=turn.island.keys.select { |s| landing.call(s) && !@enemy.key?(s) && mine_danger(s).zero? }.min_by { |s| [turn.island[s],s] }
      return unless sector && shore
      crew=shuttle_volunteers(turn)
      return if crew.empty?
      sea=@chart.adjacent(shore).select { |s| @chart.wet[s] && water.key?(s) }.min_by { |s| [water[s],s] }
      (@shuttle_ports||={})[ship[0]]=[shore,sea,turn.tick+960]
      reserve_shuttle(ship,sector,crew)
    end

    # True while the crew of a boat is still on its way aboard.
    def gather_boat_crew(turn,ship)
      shore,sea,deadline=@shuttle_ports&.[](ship[0])
      return false unless shore
      crew=turn.units.select { |u| @shuttle_workers[u[0]]==ship[0] }
      if crew.empty? || turn.tick>=deadline
        @shuttle_ports.delete(ship[0])
        return false
      end
      ready=ship[2]==sea
      @seat.order(:move,[ship[0]],sea) unless ready || ship[5]==[:move,sea]
      crew.reject { |u| u[2]==shore || u[5]==[:move,shore] }.each { |u| ready=false; @seat.order(:move,[u[0]],shore) }
      return true unless ready && crew.all? { |u| u[2]==shore }
      @shuttle_ports.delete(ship[0]) if @seat.order(:embark,crew.map(&:first),ship[0])==:ok
      true
    end
  end
end
