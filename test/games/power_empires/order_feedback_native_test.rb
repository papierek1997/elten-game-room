require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/match'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
w=pe::World.new(map:pe::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],deposits:{0=>[30,30]})
seat=pe::Seat.new(w,0)
said=[]
field=pe::Playfield.new(seat,announce:->(s){said<<s},choose:->(*){},objective:->{''},confirm:->(*){true})
view=field.instance_variable_get(:@view)
worker=seat.roster.find { |r| r[1]==:worker }.first
gate=w.send(:create,0,:gate,0,exit_to:1)
view.directory_select([worker]); field.instance_variable_set(:@target,[0,[:own,gate.id]])
field.send(:use_target)
assert_equal('Garrison Gate 1',said.last)
500.times { w.step; break if seat.roster.find { |r| r[0]==worker }[5]&.first==:aboard }
view.directory_select([gate.id])
assert(field.send(:describe_selection).include?("Posts: 1 of #{pe::World::TRANSPORT[:gate]}"),field.send(:describe_selection))
field.send(:issue_order,view.actions.find { |a| a.first==:unload })
assert_equal('Dismiss the guard',said.last)
assert(field.send(:describe_selection).include?("Posts: 0 of #{pe::World::TRANSPORT[:gate]}"),field.send(:describe_selection))
view.directory_select([worker]); field.instance_variable_set(:@target,[0,[:deposit,1]])
field.send(:use_target)
assert_equal('Gather timber',said.last)
field.send(:use_target,1)
assert_equal('Queued: Gather timber',said.last)
match=pe::Match.new(w,%w[A B]); seq=w.summary(0)[:sequence]+1
body={'n'=>seq,'cmd'=>'contextual','ids'=>[worker],'target'=>[0,0,2,gate.id]}
receipt=match.order_receipt('A',body)
assert_equal([seq,'ok',[[:embark,gate.id,[worker]]]],receipt)
assert_equal(receipt,match.order_receipt('A',body),'Repeated receipt lost its actual command')
assert_equal(receipt,match.view('A',sector:0)['receipt'])
assert_equal([],match.order_confirmation('B',seq),'Other player read command details')
assert(said.none? { |s| s=='Order given.' || s=='Order queued.' },'Generic acknowledgement remained')
puts 'Order speech: default garrison, dismissal, occupancy, gathering, queue and private duplicate-safe receipts passed.'
