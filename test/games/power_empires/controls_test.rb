require_relative '../../../lib/power_empires/controls'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
map = GameRoomPowerEmpires::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]])
w=GameRoomPowerEmpires::World.new(map:map,starts:[0,3],deposits:{0=>[12,20]},garrisons:[{worker:2,infantry:2},{infantry:2}])
s=GameRoomPowerEmpires::Seat.new(w,0)
f=GameRoomPowerEmpires::Controls.new(s)
assert_equal([],f.actions)
assert_equal(false,f.select_one(99))
assert(f.select_one(f.local_units.first[0]))
assert_equal(1,f.selection.size)
f.select(:idle)
assert_equal(1,f.selection.size,'W must not unexpectedly send every idle worker to one job')
first=f.selection.first[0]
f.select(:idle)
assert(first!=f.selection.first[0])
f.select(:worker)
assert_equal(2,f.selection.size)
assert_equal(2,f.group(3,remember:true).size)
old=f.actions.find { |k,target,_| k==:build && target.first == :farm }
assert(f.move(1,0))
assert_equal(:unavailable,f.execute(old),'Old menu built at the wrong cursor location')
assert_equal(1,s.summary[:sequence],'Saving a formation is one command; viewing another sector is not')
assert_equal(2,f.group(3).size)
assert_equal(1,f.sector,'Recalling a group is not a camera move')
assert_equal(:unavailable,f.execute(old))
f.focus_selection
assert_equal(:ok,f.execute(old))
f.select(:forces)
assert_equal(2,f.selection.size)
assert(f.move(1,0,stride:5))
assert_equal(3,f.sector)
assert_equal(false,f.move(1,0))
assert_equal(:unknown,f.inspect_sector[:visibility])
advance=f.actions.find { |k| k[0]==:advance }
assert_equal(:ok,f.execute(advance))
assert_equal(3,s.summary[:sequence])
other=GameRoomPowerEmpires::Seat.new(w,1)
assert_equal(:ok,other.order(:advance,other.roster.select { |r| r[1]==:infantry }.map(&:first),0))
start_hp=GameRoomPowerEmpires::World::TROOPS.fetch(:infantry).first
both_hit=-> { [s,other].all? { |r| r.roster.any? { |u| u[1]==:infantry && u[3]<start_hp } } }
150.times { w.step; break if both_hit.call }
assert(both_hit.call,'Opposing armies passed through one another without fighting')
assert([s,other].all? { |r| r.roster.select { |u| u[1]==:infantry }.all? { |u| [1,2].include?(u[2]) } },'The meeting must occur near the boundary, not at the far base')
puts 'Power Empires: contextual menus, independent cursor, stale choices, saved groups and meeting on an edge passed.'
