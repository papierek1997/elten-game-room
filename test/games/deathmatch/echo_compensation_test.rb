require 'digest'
class SoundEffect; end
require_relative '../../../lib/deathmatch/echo_compensation'
require_relative '../../../lib/deathmatch/echo_effect'
require_relative '../../../lib/deathmatch/audio'

class FloorEchoEngine
  attr_reader :count

  def initialize
    @count = 0
  end

  def add_effect(*) = @count += 1
  def remove_effect(*) = nil
  def set_bilinear(*) = nil
  def process(_handle, audio, *) = audio.unpack('e*').flat_map { |value| [value, value] }.pack('e*')
end

class Audio3DEffect
  def self.engine(*) = @engine ||= FloorEchoEngine.new
end

def assert(value, message)
  raise message unless value
end

Profile = GameRoomDeathmatch::EchoCompensation
Effect = GameRoomDeathmatch::EchoEffect
FOOT = [0.0, -1.0, 0.0].freeze
WALL = {delay: 0.003, gain: 0.8, position: [1.0, -1.0, 0.0], material: :wall}.freeze
DOOR = WALL.merge(position: [-1.0, -1.0, 0.0], material: :door).freeze
ROOT = File.expand_path('../../..', __dir__)

expected = Dir.glob('deathmatch_step*.opus', base: File.join(ROOT, 'Audio')).map { |name| File.basename(name, '.opus') }.sort
assert(Profile::AMOUNTS.keys.sort == expected, 'Every recorded step, including legacy fallback, must have calibration')
assert((GameRoomDeathmatch::Audio::STEP_ASSETS - Profile::AMOUNTS.keys).empty?, 'SURFACE_BANKS contains an uncalibrated recording')
Profile::AMOUNTS.each do |asset, amount|
  assert(amount.finite? && (0.0..Profile::MAX_AMOUNT).cover?(amount), "Unbounded profile #{asset}")
  assert(Digest::SHA256.file(File.join(ROOT, 'Audio', "#{asset}.opus")).hexdigest == Profile::SOURCE_SHA256.fetch(asset), "Stale calibration #{asset}")
end
%w[deathmatch_step_12_1 deathmatch_step_12_2 deathmatch_step_10_1 deathmatch_step_13_1 deathmatch_step_20_1 deathmatch_step_22_1].each do |asset|
  assert(Profile.for(asset).zero?, "Bright reference must be neutral: #{asset}")
end
%w[deathmatch_step_6_1 deathmatch_step_6_2 deathmatch_step_7_1 deathmatch_step_7_2 deathmatch_step_36_1 deathmatch_step_36_2].each do |asset|
  assert(Profile.for(asset) > 0, "Dull bank needs compensation: #{asset}")
end
assert(Profile.for('future_step').zero? && Profile.for(nil).zero?, 'Unknown assets must stay neutral')

samples = Array.new(1107) { |i| 0.05 * Math.sin(i * 0.8) + 0.1 * Math.sin(i * 0.013) }
pcm = samples.pack('e*')
amount = Profile.for('deathmatch_step_36_1')

def render(pcm, taps, brightness, frequency: 48_000, source_samples: true, instance: nil)
  chunk = frequency / 50
  fx = instance || Effect.new
  fx.configure(foot: FOOT, taps: taps, gain: 1.0, brightness: brightness,
    source_samples: source_samples ? pcm.bytesize / 4 : nil).reset
  output = ''.b
  (0...pcm.bytesize).step(chunk * 4) do |offset|
    output << fx.process(pcm.byteslice(offset, chunk * 4), frequency, 1)
  end
  output
ensure
  fx&.close unless instance
end

def close_to(actual, expected, message)
  assert(actual.size == expected.size, "#{message}: length")
  assert(actual.zip(expected).all? { |a, b| (a - b).abs < 0.000003 }, message)
end

assert(render(pcm, [], amount) == render(pcm, [], 0), 'Compensation changed the dry HRTF path')
assert(render(pcm, [DOOR], amount) == render(pcm, [DOOR], 0), 'Compensation changed closed-door filtering')
assert(render(pcm, [WALL], Profile.for('deathmatch_step_12_1')) == render(pcm, [WALL], 0), 'Reference changed')
assert(render(pcm, [WALL], amount) != render(pcm, [WALL], 0), 'Dull wall echo was not brightened')

[24_000, 48_000].each do |rate|
  dry = render(pcm, [], 0, frequency: rate).unpack('e*')
  wet = render(pcm, [WALL], amount, frequency: rate).unpack('e*')
  actual = wet.each_with_index.map { |value, i| (value - (dry[i] || 0.0)) / (0.8 * Effect::OUTPUT_GAIN) }
  alpha = 1 - Math.exp(-2 * Math::PI * Profile::CUTOFF_HZ / rate)
  low1 = low2 = 0.0
  filtered = pcm.unpack('e*').map do |sample|
    low1 += alpha * (sample - low1)
    high = sample - low1
    low2 += alpha * (high - low2)
    sample + amount * (high - low2)
  end
  delay = (rate * WALL[:delay]).round
  expected_echo = ([0.0] * delay + filtered).flat_map { |value| [value, value] }
  close_to(actual, expected_echo, "Filter or physical delay wrong at #{rate} Hz")
end

dry = render(pcm, [], 0).unpack('e*')
wall = render(pcm, [WALL], amount).unpack('e*')
door = render(pcm, [DOOR], 0).unpack('e*')
mixed = render(pcm, [WALL, DOOR], amount).unpack('e*')
expected_mix = Array.new(mixed.size) { |i| (wall[i] || 0.0) + (door[i] || 0.0) - (dry[i] || 0.0) }
close_to(mixed, expected_mix, 'Wall brightening leaked into door/dry branches')

fx = Effect.new
first = render(pcm, [WALL, DOOR], amount, instance: fx)
assert(first == render(pcm, [WALL, DOOR], amount, instance: fx), 'Replay retained brightener state')
assert(render(pcm, [WALL], 0, instance: fx) == render(pcm, [WALL], 0), 'Neutral reconfiguration retained compensation')
fx.configure(foot: FOOT, taps: [WALL, DOOR], gain: 1.0, brightness: amount, source_samples: samples.size).reset
fx.process(pcm.byteslice(0, 3840), 48_000, 1)
copy = fx.audio_clone
cloned = copy.process(pcm.byteslice(0, 3840), 48_000, 1)
cloned << copy.process(pcm.byteslice(3840..-1), 48_000, 1)
assert(cloned == first, 'Clone lost compensation or copied live filter state')
copy.close
fx.close

engine = Audio3DEffect.engine
before = engine.count
render(pcm, [WALL, DOOR], amount)
assert(engine.count - before == 3, 'Brightening added a native HRTF instance')
assert(Effect::MAX_TAPS == 6, 'Tap cap changed')
[Float::NAN, Float::INFINITY, -1, Profile::MAX_AMOUNT + 1].each do |bad|
  rejected = false
  begin
    Effect.new.configure(foot: FOOT, taps: [WALL], gain: 1.0, brightness: bad)
  rescue ArgumentError
    rejected = true
  end
  assert(rejected, 'Invalid brightening coefficient accepted')
end
puts 'PASS step compensation: all asset hashes/profiles, neutral defaults, dry/door invariance, two-pole wall filtering, exact delay, streaming/tail/reset, native instance cap'
