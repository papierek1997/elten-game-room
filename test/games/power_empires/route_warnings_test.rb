# frozen_string_literal: true
require_relative '../../../lib/power_empires/project_board'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
m=pe::MapProject.build(name:'Gates',width:5,height:1,players:2)
m.start_here(1,0,true)
m.start_here(2,4,true)
m.add_deposit(2,[0,100])
m.add_deposit(2,[1,100])
m.cells[2]['army']=[[0,'massive_gate',1,100,1],[0,'massive_gate',1,100,3],[0,'archer',15,100]]
m.claim_on_entry(0,2)
before=JSON.generate(m.data)
warnings=m.route_warnings
assert_equal(2,warnings.count { |x| x.first==:isolated })
assert_equal(4,warnings.count { |x| x.first==:resource })
assert(warnings.include?([:closed_claim,2,0,nil]))
assert_equal([],m.issues)
assert(m.preview)
assert_equal(before,JSON.generate(m.data))
m.cells[2]['army'].shift(2)
assert_equal([],m.route_warnings)
m.claim_on_entry(0,1)
assert_equal([[:unequal,1,0,[1,3]]],m.route_warnings)
m.data['stone']=true
assert_equal(2,m.route_warnings.count { |x| x.first==:resource && x.last==2 })
puts 'Initial routes, neutral barriers, distances, stone and advisory validation passed.'
