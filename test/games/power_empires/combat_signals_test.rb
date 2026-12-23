# frozen_string_literal: true
require_relative '../../../lib/power_empires/world'
require_relative '../../../lib/power_empires/soundscape'
require_relative '../../../lib/game_sounds'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
include GameRoomPowerEmpires

# The third player can see the fight, but neither side belongs to them.
land=Terrain.new(7,1,types:[:plain]*7,passages:(0...6).map { |s| [s,s+1] })
battle=World.new(map:land,starts:[0,6,3],deposits:{},garrisons:[{},{},{}])
archer=battle.send(:lent_unit,0,:archer,3)
victim=battle.send(:lent_unit,1,:infantry,3)
archer.plot=Terrain.point(-15,0)
victim.plot=Terrain.point(15,0)
victim.order=[:hold]
archer.order=[:hold]
battle.observe_audio('watch',nil,1,3)
battle.observe_audio('follow',0,1,3)
battle.step
signals=->(rows) { rows.map { |r| r[1] } & [:attack_alert,:offensive_signal] }
attack=battle.take_activity(0)
defence=battle.take_activity(1)
bystander=battle.take_activity(2)
assert_equal([:offensive_signal],signals.call(attack))
assert_equal([:attack_alert],signals.call(defence))
assert_equal([],signals.call(bystander))
assert(bystander.any? { |r| r[1]==:arrow })
assert_equal([:attack_alert],signals.call(battle.observe_audio('watch',nil,1,3)))
assert_equal([:offensive_signal],signals.call(battle.observe_audio('follow',0,1,3)))
6.times { battle.step }
assert_equal([],signals.call(battle.take_activity(0)))
battle.send(:report_combat_activity,{},{},{[0,3]=>1},nil)
assert(battle.take_events(0).any? { |r| r[1]==:offensive && r[3]==:mixed })
assert_equal([],signals.call(battle.take_activity(0)))

# Exercise the real positional mixer and the ELTEN asset handle boundary.
voice=Class.new do
  attr_accessor :pan,:volume,:position
  attr_reader :closed
  def playing?; !!@playing; end
  def play; @playing=true; end
  def stop; @playing=false; end
  def close; stop; @closed=true; end
end
host=Object.new
enabled=true
volume=0.5
handles={}
host.define_singleton_method(:create_sound_from_asset) { |name| handles[name]=voice.new }
host.define_singleton_method(:game_room_sound_enabled?) { |_| enabled }
host.define_singleton_method(:game_room_sound_volume) { |_| volume }
bank=Bank.new(host,ids:[1078,6123])
assert(bank.warm(2))
assert(handles.keys.all? { |name| GameRoomSounds::ASSET_NAMES.include?(name) })
charge=handles.fetch('power_empires_6123')
alarm=handles.fetch('power_empires_1078')
mix=Soundscape.new(bank,7)
assert_equal([6123],mix.render(attack,tick:1,listener:3).map(&:last))
assert(charge.playing? && charge.volume.positive? && charge.volume<=0.5)
assert_equal([1078],mix.render(defence,tick:2,listener:3).map(&:last))
assert(alarm.playing? && !charge.playing?)
assert_equal([],mix.render(attack,tick:12,listener:3))
alarm.stop
assert_equal([1078],mix.render(attack+defence,tick:22,listener:3).map(&:last))
bank.silence_effects
enabled=false
assert_equal([],mix.render(attack,tick:32,listener:3))
enabled=true
volume=0
assert_equal([],mix.render(attack,tick:42,listener:3))
volume=1
assert_equal([6123],mix.render(attack,tick:52,listener:3).map(&:last))
bank.close
assert(handles.values.all?(&:closed))
puts 'Power Empires: private combat calls, priority, repeat suppression and volume gates passed.'
