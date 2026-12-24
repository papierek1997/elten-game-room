require_relative '../../../lib/power_empires/match'
require_relative '../../../lib/power_empires/cues'
require_relative '../../../lib/power_empires/soundscape'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
frame=pe::Cues::Frame.new
frame.listen(0,10)
frame.add([0,:walk,pe::Terrain::CENTER],1)
200.times { |i| frame.add([20+i%80,:mine,pe::Terrain::CENTER],1) }
frame.add([99,:attack_alert,pe::Terrain::CENTER],1)
rows=frame.drain(1) { true }
assert_equal(2,rows.size)
assert(rows.any? { |s,c| s==0 && c==:walk },'Distant economy evicted nearby footsteps')
assert(rows.any? { |s,c| s==99 && c==:attack_alert },'Distant alarm was lost')
frame.add([0,:walk,pe::Terrain::CENTER],2)
frame.listen(99,10)
frame.add([99,:walk,pe::Terrain::CENTER],2)
assert_equal([[99,:walk,pe::Terrain::CENTER]],frame.drain(2) { true },'Listener move retained old local sounds')
100.times { |i| frame.add([99,:walk,i],3) }
assert_equal(pe::Cues::FRAME_LIMIT,frame.drain(3) { true }.size,'Local audio lost its memory bound')

map=pe::Terrain.new(10,10,types:[:plain]*100,passages:(0...9).map { |s| [s,s+1] })
w=pe::World.new(map:map,starts:[0,9],deposits:{},garrisons:[{},{}])
match=pe::Match.new(w,%w[Alice Bob])
match.view('Alice',sector:0,listener:0)
match.view('unknown',sector:9,listener:9)
assert_equal(nil,match.view('Alice',sector:0,listener:100))
w.send(:record_sound,0,[0,:walk,pe::Terrain::CENTER])
100.times { |i| w.send(:record_sound,0,[20+i%80,:mine,i]) }
assert_equal([[0,:walk,pe::Terrain::CENTER]],match.sound_frame('Alice'))
assert_equal([],match.sound_frame('Bob'),'Listener selection leaked private sound')

# Nearby noise, unlike the already covered distant noise, used to evict
# footsteps before the mixer received them. Check both arrival orders.
[true,false].each do |movement_first|
  packed=pe::Cues::Frame.new
  packed.listen(0,10)
  step=[0,:walk,pe::Terrain::CENTER]
  packed.add(step,1) if movement_first
  80.times { |i| packed.add([0,:mine,i],1) }
  packed.add(step,1) unless movement_first
  80.times { |i| packed.add([0,:melee,100+i],1) }
  packed.add([99,:attack_alert,pe::Terrain::CENTER],1)
  received=packed.drain(1) { true }
  assert(received.include?(step),'Nearby work/combat erased all movement')
  assert_equal(pe::Cues::FRAME_LIMIT,received.size)
  sink=Object.new
  def sink.play(*,**); true; end
  mix=pe::Soundscape.new(sink,10)
  played=mix.render(received,tick:1,listener:0)
  assert(played.any? { |row| row[2]==:walk },'Mixer used all voices before playing movement')
  assert_equal(:attack_alert,played.first[2],'Movement displaced the first critical alarm')
  assert(played.size<=8,'Movement expanded the voice budget')
end
puts 'Audio: listener filtering before bounded admission, remote interest, alarms, privacy and cursor changes passed.'
