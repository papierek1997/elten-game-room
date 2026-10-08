require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../support/deathmatch_audio'

def assert(value, message)
  raise message unless value
end

class BassFXEffect
  def self.available? = true
end

class EchoEffect < BassFXEffect
  attr_accessor :delay, :wet_mix, :enabled
  attr_reader :options, :updates

  def initialize(**options)
    @options, @updates = options, 0
    @delay, @wet_mix, @enabled = options[:delay], options[:wet_mix], options[:enabled]
  end

  def delay=(value)
    @updates += 1
    @delay = value
  end
end

class DoorEchoSound < RadarSoundProbe
  attr_reader :effects

  def effect_add(effect)
    (@effects ||= []) << effect
  end
end

class DoorEchoProgram < RadarProgramProbe
  def create_sound_from_asset(asset, loop:)
    sound = DoorEchoSound.new
    @sounds << [asset, loop, sound]
    sound
  end

  def strength=(value)
    @strength = value
  end

  private

  def deathmatch_preferences
    {'echo' => @echo != false, 'echo_strength' => @strength || 6}
  end

  public

  attr_writer :echo
end

clock = GameRoomDeathmatch::Maps.fetch('rtr_clocktower')
audio = GameRoomDeathmatch::Audio.new(RadarProgramProbe.new)
audio.map = clock
definitions = audio.instance_variable_get(:@doors).definitions
labels = audio.instance_variable_get(:@door_labels)
assert(definitions.length == 25 && labels.length == 25, 'Clocktower door count changed')
assert(labels.uniq.length == 6, "Clocktower does not use all six door loops: #{labels.tally}")
touching = ->(a, b) { (definitions[a][:x] - definitions[b][:x]).abs + (definitions[a][:y] - definitions[b][:y]).abs == 1 }
doorways = []
definitions.each_index do |index|
  group = doorways.find { |cells| cells.any? { |cell| touching.(cell, index) } }
  group ? group << index : doorways << [index]
end
assert(doorways.length == 13, "Clocktower doorway grouping changed: #{doorways.length}")
doorways.each do |cells|
  assert(cells.map { |index| labels[index] }.uniq.length == 1, 'Two cells of one doorway got different sounds')
end
ordered = doorways.sort_by { |cells| cells.map { |index| [definitions[index][:y], definitions[index][:x]] }.min }.map { |cells| labels[cells.first] }
assert(ordered.each_cons(2).none? { |a, b| a == b }, "Neighbouring Clocktower doorways share a sound: #{ordered.inspect}")
sample = doorways.find { |cells| cells.length == 2 }.first
asset = audio.send(:door_asset, sample, 'open')
assert(asset == "rtr_door_#{labels[sample]}_open", 'Open/close cues ignore the assigned doorway sound')
audio.map = GameRoomDeathmatch::Maps.fetch('rtr_club')
assert(audio.instance_variable_get(:@door_labels).uniq == ['default'], 'Door variety leaked into a map that was not chosen')
audio.close
puts 'PASS Clocktower doorways cycle through all six door loops; doorway cells match; other maps unchanged'

def door_map
  GameRoomDeathmatch::Maps::Map.new(id: 'door_echo', name: 'Door echo', width: 40, height: 40,
    tile_runs: [['1', 1600]], doors: [{x: 5, y: 4, label: 'adoor'}, {x: 4, y: 20, label: 'hdoor'}],
    loot_header: '0', ambient: [], entities: [], warnings: [])
end

def snapshot(x)
  {'p' => [[x, 4.0, 0.0, 100, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529]], 'fx' => []}
end

program = DoorEchoProgram.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = door_map
audio.load
state = snapshot(4.0)
state['d'] = GameRoomDeathmatch::Doors.new(door_map).state
audio.update(state, viewer: 0, paused: false)
near, far = %w[adoor hdoor].map { |label| program.sounds.find { |name, _, _| name == "rtr_door_#{label}_loop" }.last }
near_echo, far_echo = [near, far].map { |sound| sound.effects.grep(EchoEffect).first }
assert(near_echo && far_echo, 'Door loops did not receive their echo effect')
assert(near_echo.options[:feedback] == 0.0 && near_echo.options[:stereo] == false, 'Door echo must be a single non-feedback reflection')
cell = GameRoomDeathmatch::WorldAudio::DOOR_ECHO_CELL
speed = GameRoomDeathmatch::EchoGeometry::SOUND_SPEED
assert((near_echo.delay - (2 * 1.0 * cell / speed).round(4)).abs < 1e-9, "Near door delay #{near_echo.delay}")
assert(near_echo.enabled && near_echo.wet_mix > 0.5, "Near door echo is too weak: #{near_echo.wet_mix}")
assert(!far_echo.enabled, 'A door beyond the echo range kept its echo enabled')
updates = near_echo.updates
5.times { audio.update(state, viewer: 0, paused: false) }
assert(near_echo.updates == updates, 'A standing listener keeps rewriting the echo parameters')
state = snapshot(1.0)
state['d'] = GameRoomDeathmatch::Doors.new(door_map).state
audio.update(state, viewer: 0, paused: false)
assert(near_echo.delay > (2 * 1.0 * cell / speed) && near_echo.wet_mix < 0.71, 'Moving away did not lengthen and soften the door echo')
program.strength = 0
audio.refresh_preferences
audio.update(state, viewer: 0, paused: false)
quiet = near_echo.wet_mix
program.strength = 12
audio.refresh_preferences
audio.update(state, viewer: 0, paused: false)
assert(near_echo.wet_mix > quiet, 'Echo strength preference does not scale the door echo')
audio.close
program = DoorEchoProgram.new
program.echo = false
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = door_map
audio.load
state = snapshot(4.0)
state['d'] = GameRoomDeathmatch::Doors.new(door_map).state
audio.update(state, viewer: 0, paused: false)
assert(program.sounds.none? { |name, _, sound| name.start_with?('rtr_door_') && sound.effects&.any? }, 'Disabled echo still attached door echoes')
audio.close
puts 'PASS door echo: distance delay, closeness wetness, range cut-off, stable parameters, strength and off switch'
