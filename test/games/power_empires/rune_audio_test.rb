# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/match'
require_relative '../../../lib/power_empires/soundscape'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |i| [i,i+1] }),
  starts:[0,7],deposits:{},workers:1)
circle=w.send(:create,0,:rune_circle,0)
keeper=w.send(:lent_unit,0,:mage,0)
keeper.plot=circle.plot
code=r::Cues::AMBIENT.index(:rune_circle)
rows=-> { w.ambient_sources(0,0) }
heard=-> { rows.call.include?([0,code,circle.plot]) }
assert(!heard.call,'An empty circle must be silent')
seat=r::Seat.new(w,0)
assert_equal(:ok,seat.order(:embark,[keeper.id],circle.id))
4.times { w.step }
assert(heard.call,'An occupied circle must be audible')
assert(!w.ambient_sources(1,0).any? { |_,c,_| c==code },'The sound disclosed a hidden circle')
circle.hp=1
assert(heard.call,'A nonflammable circle must not turn into a generic fire sound')
match=r::Match.new(w,%w[A B])
assert_equal(rows.call,match.view('A',sector:0)['ambient'])

handle=Struct.new(:pan,:position,:volume,:plays,:closed) do
  def play; raise 'Closed voice reused' if closed; self.plays=(plays||0)+1; end
  def playing?; false; end # Natural end between the bounded ambience intervals.
  def stop; end
  def close; self.closed=true; end
end
opened=[]; enabled=true
host=Object.new
host.define_singleton_method(:create_sound_from_asset) do |name,loop:false|
  raise 'Unexpected asset' unless name=='power_empires_6114'
  raise 'The short cue must not loop' if loop
  value=handle.new; opened<<value; value
end
host.define_singleton_method(:game_room_sound_enabled?) { |_| enabled }
host.define_singleton_method(:game_room_sound_volume) { |_| 0.5 }
bank=r::Bank.new(host,ids:[])
mix=r::Soundscape.new(bank,8,rng:Random.new(4))
only_circle=-> { rows.call.select { |_,c,_| c==code } }
180.times { |tick| mix.ambience(only_circle.call,tick:tick,listener:0); bank.warm }
assert_equal(1,opened.size,'Natural ends must reuse the prepared voice')
assert(opened.first.plays.between?(2,4),'An ambience must not restart on every frame')
assert(opened.first.volume.positive? && opened.first.volume<=0.5)
enabled=false
mix.ambience(only_circle.call,tick:180,listener:0)
assert(opened.first.closed,'Disabling the effect must release its voice')
enabled=true
10.times { |n| mix.ambience(only_circle.call,tick:181+n,listener:0); bank.warm }
assert_equal(2,opened.size)
assert_equal(:ok,seat.order(:unload,[circle.id],0))
assert(!heard.call)
mix.ambience(only_circle.call,tick:191,listener:0)
assert(opened.all?(&:closed),'Releasing the keeper must release the sound')
keeper.plot=circle.plot
assert_equal(:ok,seat.order(:embark,[keeper.id],circle.id))
4.times { w.step }
80.times { |n| mix.ambience(only_circle.call,tick:192+n,listener:0); bank.warm }
assert(heard.call)
bank.close
assert(opened.all?(&:closed),'Leaving the game must release every circle voice')
puts 'Runic circle audio: occupied-only private source, remote view, bounded repeats, volume/enable gates and released handles passed.'
