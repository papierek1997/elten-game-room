require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../support/assertions'
require_relative '../../support/elten_array_shuffle'
include GameRoomTest::Assertions
configs = [[:crossroads, 17], [:riverlands, 61], [:highlands, 104]]
configs.each do |name, seed|
  config = GameRoomPowerEmpires::Scenarios.skirmish(name, 2, seed: seed)
  outcomes = 2.times.map do |swap|
    w = GameRoomPowerEmpires::World.new(**config)
    seats = 2.times.map { |i| GameRoomPowerEmpires::Seat.new(w,i) }
    leaders = seats.each_with_index.map { |s,i| GameRoomPowerEmpires::Commander.new(s,seed: seed + (i^swap)) }
    enemy_seen = false
    army = 0
    10000.times do |j|
      leaders.each(&:update)
      w.step
      if (j%80).zero?
        army = [army, *seats.map { |s| s.roster.count { |u| [:archer,:infantry].include?(u[1]) } }].max
        enemy_seen ||= seats.each_with_index.any? { |s,i| s.visible_sectors.any? { |p|
          s.survey(p)[:counts].any? { |(owner,_k),n| owner != i && n > 0 } } }
      end
      break if w.outcome
    end
    assert(army >= 3 && enemy_seen, "#{name}: no working recruitment/scouting; army=#{army}")
    assert(!w.outcome.nil?, "#{name}: commanders stalled at #{w.tick}: #{seats.map { |s| [s.summary,s.roster.group_by { |u| u[1] }.transform_values(&:size)] }}")
    [w.outcome,w.tick]
  end
  puts "Power Empires #{name}: #{outcomes.inspect} (seat, finishing tick)."
end
