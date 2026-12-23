# frozen_string_literal: true
require_relative '../../../lib/power_empires/alerts'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
r::Alerts::PRIORITY.each_key do |kind|
  expected=r::SpeechPriority::OUTCOMES.include?(kind) ? :outcome : :ordinary
  assert_equal(expected,r::SpeechPriority.category([0,kind,0,nil,1]))
end
assert_equal(:first_attack,r::SpeechPriority.category([0,:attack,2,:ranged,1,true]))
a=r::Alerts.new
entries=[[0,:surrender,0,1,1],[1,:eliminated,0,2,1],[2,:defeat,0,nil,1]]
assert_equal(entries[0],a.ingest(entries,tick:20),'Outcomes must be chronological even after delayed delivery')
assert_equal(entries.drop(1),a.finish,'Battle completion lost the remaining outcomes')
assert_equal([],a.finish,'Completion repeated outcomes')
a.select_channel(:alerts)
assert_equal(:defeat,a.browse(-1)[1],'Completion erased history')

a=r::Alerts.new
assert_equal(:defeat,a.ingest([[0,:defeat,0,nil,1],[1,:surrender,0,3,1]],tick:1)[1])
assert_equal(:surrender,a.finish.first[1],'Own defeat erased another outcome')
a=r::Alerts.new
assert_equal(:surrender,a.ingest([[0,:surrender,0,1,1],[0,:eliminated,0,2,1]],tick:0)[1])
assert_equal([],a.finish(audible:false),'Covered completion spoke')
assert_equal([],a.finish,'Returning replayed covered outcomes')

a=r::Alerts.new
a.user_input(0)
assert_equal(nil,a.ingest([[0,:researched,0,:shafts,1]],tick:0))
assert_equal(nil,a.ingest([],tick:13),'Stale economy entered native queue')
a.select_channel(:economy)
assert_equal(:researched,a.browse(-1)[1])

a=r::Alerts.new
a.user_input(0)
a.ingest(100.times.map { |i| [0,:built,i,:farm,1] },tick:0)
assert(a.instance_variable_get(:@pending).size<=r::Alerts::PENDING_KEEP)
assert_equal(:surrender,a.ingest([[1,:surrender,0,1,1],[2,:eliminated,0,2,1]],tick:2)[1])
assert_equal([:eliminated],a.finish.map { |row| row[1] },'Completion drained stale ordinary announcements')
assert_equal(nil,a.ingest([],tick:3))

puts 'Speech selection: chronological outcomes, terminal drain, silent background, bounded history and pre-submission expiry passed.'
