require_relative '../../../lib/power_empires/alerts'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
[0.5,1,2,4].each do |speed|
  now=0.0
  a=r::Alerts.new(clock:->{now})
  a.ingest([[0,:lost,0,:archer,2],[0,:lost,0,:mill,1]],tick:0)
  snapshot=a.browse(-1)
  assert_equal({archer:2,mill:1},snapshot[3])
  1.upto(15) do |tick|
    now=tick*0.25/speed
    notes=tick==6 ? [[6,:lost,0,:archer,3]] : []
    assert_equal(nil,a.ingest(notes,tick:tick),'Speech preceded the four-second game window')
  end
  now=4.0/speed+0.01
  first=a.ingest([],tick:16)
  assert_equal({archer:5,mill:1},first[3])
  assert_equal({archer:2,mill:1},snapshot[3],'An already read buffer entry mutated')
  spoken_at=now
  speech=[]
  17.upto(80) do |tick|
    now=tick*0.25/speed+0.01
    notes=[17,25,33].include?(tick) ? [[tick,:lost,0,:infantry,1]] : []
    line=a.ingest(notes,tick:tick)
    next unless line && line[1]==:losses
    assert(now-spoken_at>=3.0,'Loss speech ignored the real-time floor')
    spoken_at=now
    speech<<line
  end
  assert_equal(3,speech.sum { |row| row[3].fetch(:infantry,0) },'Loss speech dropped or repeated counts')
  assert_equal({archer:5,mill:1},first[3],'Subsequent batches mutated delivered speech')
end

# Multiplayer delivery can lag without splitting historical windows by arrival.
a=r::Alerts.new
a.ingest([[0,:lost,1,:mill,1]],tick:20,audible:false)
a.ingest([[6,:lost,1,:archer,2]],tick:22,audible:false)
assert_equal({mill:1,archer:2},a.browse(-1)[3])
assert_equal(nil,a.browse(-1))

# A defeat interrupts the wait and prevents a following stale loss announcement.
now=0.0
a=r::Alerts.new(clock:->{now})
a.ingest([[0,:lost,0,:archer,1]],tick:0)
now=4.0
assert_equal(:losses,a.ingest([],tick:16)[1])
a.ingest([[17,:lost,1,:mill,1]],tick:17)
assert_equal(:defeat,a.ingest([[18,:defeat,0,0,1]],tick:18)[1])
now=10.0
assert_equal(nil,a.ingest([],tick:40))

a=r::Alerts.new(clock:->{now})
a.ingest([[0,:lost,0,:archer,1]],tick:0)
assert_equal(:surrender,a.ingest([[16,:surrender,1,1,1]],tick:16)[1],'Surrender waited behind grouped losses')
assert_equal(:eliminated,a.ingest([[17,:eliminated,2,2,1]],tick:17)[1],'Elimination waited for speech spacing')
puts 'Loss windows: four simulation seconds at every speed, three real seconds between speech, mixed casualties, late delivery and defeat passed.'
