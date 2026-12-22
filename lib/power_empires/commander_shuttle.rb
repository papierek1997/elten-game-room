# frozen_string_literal: true
module GameRoomPowerEmpires
  # Once the home island has no gold left to mine, an idle air transport
  # carries a few workers to known gold elsewhere and shuttles their loads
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
      ship=turn.units.select { |u| u[1]==:air_transport && u[5].nil? && !@detector_ids&.key?(u[0]) &&
        turn.units.none? { |r| r[5]==[:aboard,u[0]] } }.min_by(&:first)
      return unless ship
      sky=@chart.travelled(:air,ship[2])
      sector=gold.select { |s| sky.key?(s) }.min_by { |s| [distance(turn.home,s),s] }
      return unless sector
      spare=turn.workers.select { |u| u!=turn.builder && turn.island.key?(u[2]) && !%i[build repair repair_all embark aboard].include?(u[5]&.first) }
      room=[SHUTTLE_CREW,turn.workers.size-1].min
      return unless room.positive?
      crew=spare.sort_by(&:first).first(room)
      return if crew.empty?
      return unless @seat.order(:embark,crew.map(&:first),ship[0])==:ok
      @shuttles[ship[0]]=sector
      crew.each { |u| @shuttle_workers[u[0]]=ship[0] }
    end
  end
end
