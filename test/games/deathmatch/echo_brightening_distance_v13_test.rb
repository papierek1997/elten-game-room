require 'digest'
class SoundEffect; end
require_relative '../../../lib/deathmatch/echo_compensation'
require_relative '../../../lib/deathmatch/echo_effect'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../../lib/deathmatch/doors'
require_relative '../../../lib/deathmatch/echo_geometry'

class DistanceEchoEngine
  def add_effect(*) = 1
  def remove_effect(*) = nil
  def set_bilinear(*) = nil
  def process(_handle, audio, *) = audio.unpack('e*').flat_map { |value| [value, value] }.pack('e*')
end

class Audio3DEffect
  def self.engine(*) = @engine ||= DistanceEchoEngine.new
end

def assert(value, message)
  raise message unless value
end

Effect = GameRoomDeathmatch::EchoEffect
FOOT = [0.0, -1.0, 0.0].freeze
amount = GameRoomDeathmatch::EchoCompensation.for('deathmatch_step_6_1')
assert(amount > 0, 'Probe needs a brightened floor')
samples = Array.new(1107) { |i| 0.05 * Math.sin(i * 0.8) + 0.1 * Math.sin(i * 0.013) }
pcm = samples.pack('e*')

def render(pcm, taps, brightness)
  fx = Effect.new
  fx.configure(foot: FOOT, taps: taps, gain: 1.0, brightness: brightness, source_samples: pcm.bytesize / 4).reset
  output = ''.b
  (0...pcm.bytesize).step(960 * 4) { |offset| output << fx.process(pcm.byteslice(offset, 960 * 4), 48_000, 1) }
  output
ensure
  fx&.close
end

def wall(distance)
  {delay: 0.003, gain: 0.8, position: [1.0, -1.0, 0.0], material: :wall, distance: distance}
end

near = render(pcm, [wall(2.0)], amount)
assert(near == render(pcm, [wall(2.0).except(:distance)], amount), 'A near wall lost its full brightening')
assert(near != render(pcm, [wall(2.0)], 0.0), 'A near wall was not brightened')
assert(render(pcm, [wall(7.0)], amount) == near, 'Brightening must stay full up to 7 cells')
[9.0, 9.5, 12.0].each do |distance|
  assert(render(pcm, [wall(distance)], amount) == render(pcm, [wall(distance)], 0.0), "Wall at #{distance} cells is still brightened")
end
plain = render(pcm, [wall(8.0)], 0.0).unpack('e*')
full = render(pcm, [wall(8.0).except(:distance)], amount).unpack('e*')
half = render(pcm, [wall(8.0)], amount).unpack('e*')
mid = plain.each_index.map { |i| (plain[i] + full[i]) / 2.0 }
assert(half.each_index.all? { |i| (half[i] - mid[i]).abs < 1e-6 }, 'Brightening does not fade halfway at 8 cells')
mixed = render(pcm, [wall(2.0), wall(10.0).merge(position: [-1.0, -1.0, 0.0], delay: 0.01)], amount)
separate = render(pcm, [wall(2.0), wall(10.0).merge(position: [-1.0, -1.0, 0.0], delay: 0.01)].map { |t| t }, amount)
assert(mixed == separate, 'Mixed near and far walls are not deterministic')
door = {delay: 0.003, gain: 0.8, position: [-1.0, -1.0, 0.0], material: :door, distance: 2.0}
assert(render(pcm, [door], amount) == render(pcm, [door], 0.0), 'Door echo was brightened')

map = GameRoomDeathmatch::Maps.fetch('rtr_clocktower')
taps = GameRoomDeathmatch::EchoGeometry.reflections(17.0, 191.0, 90.0, 0, map: map, doors: GameRoomDeathmatch::Doors.new(map))[:taps]
assert(!taps.empty? && taps.all? { |tap| tap[:distance] > 8.0 }, "Clocktower hall probe changed: #{taps.map { |t| t[:distance] }.inspect}")
fx = Effect.new.configure(foot: FOOT, taps: taps, gain: 1.0, brightness: amount, source_samples: 960)
assert(fx.instance_variable_get(:@pending)[:taps].all? { |tap| tap[:bright] < 0.5 }, 'The far Clocktower hall wall keeps most of its brightening')
near_taps = GameRoomDeathmatch::EchoGeometry.reflections(1.0, 148.0, 0.0, 0, map: map, doors: GameRoomDeathmatch::Doors.new(map))[:taps]
assert(near_taps.any? { |tap| tap[:material] == :wall && tap[:distance] < 3.0 }, 'Near-wall probe lost its close wall')
puts 'PASS echo brightening is full up to 7 cells, fades to none at 9 cells, never touches doors, and the far Clocktower hall wall stays plain'
