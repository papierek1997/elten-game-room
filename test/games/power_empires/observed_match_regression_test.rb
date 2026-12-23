# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/remote_seat'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
land=r::Terrain.new(3,1,types:[:plain]*3,passages:[[0,1],[1,2]])
w=r::World.new(map:land,starts:[0,2],deposits:{},workers:2,gold:500,wood:500)
s=r::Seat.new(w,0)
worker=s.roster.find { |row| row[1]==:worker }.first
gate=w.send(:create,0,:gate,0,unfinished:true)
assert_equal(:ok,s.order(:contextual,[worker],[0,0,2,gate.id]))
assert_equal(:build,s.roster.find { |row| row.first==worker }[5].first)
2000.times { w.step;break unless gate.unfinished }
assert(!gate.unfinished,'Contextual order failed to finish the gate')
field=r::Playfield.new(s,announce:->(*){},choose:->(*){},objective:->{''},confirm:->(*){true})
assert_equal('Garrison Gate 1',field.send(:action_label,[:embark,gate.id,[worker]]))
assert_equal(:ok,s.order(:contextual,[worker],[0,0,2,gate.id]))
100.times { w.step;break if s.roster.find { |row| row.first==worker }[5]&.first==:aboard }
assert_equal(:aboard,s.roster.find { |row| row.first==worker }[5].first,'Finished gate could not be entered')
enemy=w.send(:lent_unit,1,:dragon,0)
assert(enemy.id!=enemy.unit_number,'Fixture must distinguish internal and player-facing numbers')
foreign=field.send(:objects_here).find { |target,_| target==[:entity,enemy.id,1,:dragon] }
assert_equal('Enemy Young dragon 1 Centre',foreign.last)
wire=r::Match.new(w,%w[A B])
payload=wire.view('A',sector:0)
assert(payload['objects'].include?([0,enemy.id,1,:dragon,enemy.plot,0,0,1]),'Remote view lost the visible unit number')

# Ranged weapons remain ranged at point-blank distance. A mixed hit is one alert.
%i[infantry archer mixed].each do |type|
  battle=r::World.new(map:land,starts:[0,2],deposits:{},workers:1,gold:500,wood:500)
  target=battle.send(:create,0,:hall,1)
  target.plot=r::Terrain::CENTER
  kinds=type==:mixed ? [:infantry,:archer] : [type]
  kinds.each do |kind|
    u=battle.send(:lent_unit,1,kind,1)
    u.plot=r::Terrain::CENTER
  end
  battle.step
  notes=battle.take_events(0).select { |row| row[1]==:attack }
  assert_equal(1,notes.size)
  assert_equal({infantry: :melee,archer: :ranged,mixed: :mixed}.fetch(type),notes.first[3])
end

alerts=r::Alerts.new
batch=[[10,:attack,0,:ranged,1],[10,:attack,1,:melee,1],[10,:built,2,:farm,1]]
assert_equal(0,alerts.ingest(batch,tick:10)[2])
assert_equal(nil,alerts.ingest([],tick:11))
alerts.user_input(13)
assert_equal(1,alerts.ingest([],tick:14)[2],'Urgent second-sector warning waited behind keyboard use')
assert_equal(nil,alerts.ingest([],tick:15))
assert_equal(nil,alerts.ingest([],tick:26),'Economy older than three seconds was read aloud')
alerts.select_channel(:economy)
assert_equal(:built,alerts.browse(-1)[1],'Expired speech also erased its buffer entry')
assert_equal(nil,alerts.ingest([],tick:100),'Expired alarm was spoken')

assert_equal(:ok,s.order(:resign,[]))
w.step
assert_equal([0],w.victory_surrenders)
assert(w.take_events(1).any? { |row| row[1]==:surrender && row[3]==0 },'Opponent did not receive the public capitulation')
puts 'Observed match: unfinished/finished gates, public numbering, melee/ranged/mixed alerts, buffered speech and surrender passed.'
