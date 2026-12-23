require_relative '../../../lib/power_empires/match'
require_relative '../../../lib/realtime/protocol'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
m = GameRoomPowerEmpires::Terrain.new(5,1,types: [:plain]*5,passages: [[0,1],[1,2],[2,3],[3,4]])
w = GameRoomPowerEmpires::World.new(map: m,starts: [0,4],deposits: {0=>[3,3],4=>[4,4]})
game = GameRoomPowerEmpires::Match.new(w,%w[Alice Bob])
w.send(:create,0,:farm,0) # Enough free housing to reserve the recruit immediately.
h1, h2 = [0,1].map { |i| w.owned(i).first.first }
cmd = { 'cmd'=>'train','ids'=>[h2],'target'=>'worker','n'=>1 }
assert_equal([nil,'spectator'],game.receive('Observer',cmd))
assert_equal([1,'selection'],game.receive('Alice',cmd))
assert_equal([1,'selection'],game.receive('ALICE',cmd.merge('ids'=>[h1])))
assert_equal([3,'gap'],game.receive('Alice',cmd.merge('ids'=>[h1],'n'=>3)))
assert_equal([2,'ok'],game.receive('Alice',cmd.merge('ids'=>[h1],'n'=>2)))
assert_equal([2,'ok'],game.receive('Alice',cmd.merge('ids'=>[h1],'n'=>2)))
assert_equal(16,w.summary(0)[:gold])
assert_equal(20,w.summary(1)[:gold])
assert_equal(:unknown,game.view('Bob',sector:0)['visibility'])
assert_equal(nil,game.view('Bob',sector:0)['resources'])
assert_equal([],game.view('Bob',sector:0)['rows'])
assert_equal(%w[result tick],game.view('Guest',sector:0).keys.sort)
wire = GameRoomRealtime::Protocol.encode(match:'m'*24,epoch:'e'*16,sequence:1,kind:'state',
  body:game.view('Alice',sector:0))
assert(wire.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES)
assert_equal('visible',GameRoomRealtime::Protocol.decode(wire,match:'m'*24,epoch:'e'*16)['d']['visibility'])
# Include the reliable reply envelope, not just the view. Fill a busy,
# high-numbered sector and supply visible landmarks in neighbouring squares.
tiles=Array.new(64*64,:plain)
tiles[4093]=:forest
land=GameRoomPowerEmpires::Terrain.new(64,64,types:tiles,passages:(4087...4095).map { |i| [i,i+1] })
large=GameRoomPowerEmpires::World.new(map:land,starts:(4088..4095).to_a,deposits:{4095=>[999999,999999]})
8.times do |seat|
  (GameRoomPowerEmpires::World::TROOPS.keys+[:farm,:guard]).each { |kind| large.send(:create,seat,kind,4095) }
end
names=('A'..'H').to_a
full=GameRoomPowerEmpires::Match.new(large,names)
reply=full.view('H',sector:4095)
assert(reply['last']>0)
assert(!reply['ambient'].empty?)
(0..reply['last']).each do |page|
  data=full.view('H',sector:4095,page:page)
  bytes=GameRoomRealtime::Protocol.encode(match:'m'*24,epoch:'e'*16,sequence:2**53-1,kind:'event',
    body:{'request'=>2**53-1,'client'=>'c'*16,'reply'=>'sector','data'=>data})
  assert(bytes.bytesize<=1100)
end
puts 'Power Empires: sender-bound orders, exactly-once training and bounded private views passed.'

# A spectator or an order naming someone else's army cannot remove them.
# Apply withdrawals together, not at the mercy of network packet order.
withdraw={'cmd'=>'resign','ids'=>[],'n'=>1,'target'=>nil}
[false,true].each do |both|
  battle=GameRoomPowerEmpires::World.new(map:m,starts:[0,4],deposits:{})
  referee=GameRoomPowerEmpires::Match.new(battle,%w[Alice Bob])
  assert_equal([nil,'spectator'],referee.receive('Visitor',withdraw))
  assert_equal([1,'invalid'],referee.receive('Alice',withdraw.merge('ids'=>[battle.owned(1).first.first])))
  assert_equal([1,'ok'],referee.receive('Alice',withdraw))
  assert_equal([1,'ok'],referee.receive('Alice',withdraw))
  assert(!battle.roster(1).empty?)
  referee.receive('Bob',withdraw) if both
  battle.step
  assert_equal(both ? :draw : 1,battle.outcome)
end
allied=GameRoomPowerEmpires::World.new(map:m,starts:[0,2,4],teams:[0,0,1],deposits:{})
GameRoomPowerEmpires::Match.new(allied,%w[A B C]).receive('A',withdraw)
allied.step
assert(allied.outcome.nil? && !allied.roster(1).empty?,'One player cannot surrender for a partner')
