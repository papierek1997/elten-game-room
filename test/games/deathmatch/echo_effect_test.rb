class SoundEffect
end

class EchoIdentityEngine
  attr_reader :effects, :calls, :interpolation
  attr_accessor :fail_after

  def initialize
    @effects, @calls, @interpolation = {}, [], []
    @next = 0
  end

  def add_effect(channels)
    return -1 if @fail_after && @effects.size >= @fail_after
    raise 'Expected mono binaural input' unless channels == 1
    @next += 1
    @effects[@next] = channels
    @next
  end

  def set_bilinear(handle, value)
    raise 'Missing binaural handle' unless @effects.key?(handle)
    @interpolation << value
  end

  def remove_effect(handle)
    raise 'Double free' unless @effects.delete(handle)
  end

  def process(handle, audio, *position)
    raise 'Use after free' unless @effects.key?(handle)
    @calls << [handle, position, audio.dup]
    audio.unpack('e*').flat_map { |value| [value, value] }.pack('e*')
  end
end

class Audio3DEffect
  class << self
    attr_accessor :test_engine
    def engine(*) = test_engine
  end
end

require_relative '../../../lib/deathmatch/echo_effect'

Effect = GameRoomDeathmatch::EchoEffect
DOWN = [0.0, -1.0, 0.0].freeze
RIGHT = [1.0, 0.0, 0.0].freeze

def assert(value, message)
  raise message unless value
end

def near(actual, expected, message, tolerance = 1e-6)
  assert((actual - expected).abs <= tolerance, "#{message}: #{actual} != #{expected}")
end

def failure(message)
  yield
rescue ArgumentError, RuntimeError
  return
else
  raise message
end

def echo_tap(delay, gain = 1.0, material = :wall, position = RIGHT)
  {delay: delay, gain: gain, material: material, position: position}
end

def effect(taps = [], gain: 1.0, source_samples: nil, foot: DOWN)
  Effect.new.configure(foot: foot, taps: taps, gain: gain, source_samples: source_samples).reset
end

def frame(fx, values, rate = 1000, channels = 1)
  fx.process(values.pack('e*'), rate, channels).unpack('e*').each_slice(2).map do |left, right|
    near(left, right, 'Identity engine must produce equal ears')
    left / Effect::OUTPUT_GAIN
  end
end

engine = Audio3DEffect.test_engine = EchoIdentityEngine.new
assert(Effect.available?, 'Available engine rejected')
Audio3DEffect.test_engine = nil
assert(Effect.available? == false, 'Missing engine accepted')
Audio3DEffect.test_engine = engine

fx = effect([echo_tap(0.002, 0.95)], gain: 2.0)
values = frame(fx, [1.0] + [0.0] * 19)
near(values[0], 1.0, 'Dry gain')
near(values[2], 1.9, 'Wall geometry already includes R=0.95; do not apply it twice')
assert(engine.calls.last(2).map { |call| call[1] } == [DOWN, RIGHT], 'Incorrect dry/echo directions')
assert(engine.interpolation.none?, 'Must use nearest host HRTF')
fx.close
puts 'PASS echo dry, gain, wall material and binaural direction contract'

fx = effect([echo_tap(0.002, 0.5, :door)], gain: 2.0)
values = frame(fx, [1.0] + [0.0] * 19)
alpha = 1.0 - Math.exp(-2.0 * Math::PI * 250.0 / 1000)
near(values[2], 0.9 - 0.3 * alpha, 'Door must apply full response exactly once without additional R')
near(values[3], -0.3 * alpha * (1.0 - alpha), 'Door low-pass decay')
fx.close

fx = effect([echo_tap(0.002, 0.5, :door), echo_tap(0.003, 0.25, :door), echo_tap(0.001, 0.95)])
values = frame(fx, [1.0] + [0.0] * 19)
near(values[1], 0.95, 'Wall mixed into door group')
near(values[2], 0.5 * (0.9 - 0.3 * alpha), 'Shared door first tap')
near(values[3], -0.15 * alpha * (1.0 - alpha) + 0.25 * (0.9 - 0.3 * alpha), 'Shared door second tap')
assert(engine.effects.size == 2, 'Equal directions must share one echo binaural instance')
fx.close
puts 'PASS shared door response, independent delay and same-direction grouping'

[44_100, 48_000].each do |rate|
  [0.000112, 0.000432, 0.021].each do |delay|
    count = (rate * 0.02).to_i
    fx = effect([echo_tap(delay)], source_samples: count * 2)
    values = frame(fx, [0.0] * (count - 1) + [1.0], rate)
    values += frame(fx, [0.0] * count, rate)
    expected = (delay * rate).round
    near(values[count - 1], 1.0, 'Dry boundary impulse')
    near(values[count - 1 + expected], [1.0, Effect.late_cap(delay)].min, 'Sample-aligned boundary echo')
    assert(values.size == count * 2 + expected, 'Tail length at exact full-frame EOF')
    assert(frame(fx, [0.0] * count, rate).empty?, 'Tail emitted twice')
    fx.close
  end
end
fx = effect([echo_tap(0.021)], source_samples: 23)
first = frame(fx, [0.0] * 20)
last = frame(fx, [0.0, 0.0, 1.0])
assert(first.size == 20 && last.size == 24, 'Only partial final frame must grow')
near(last[2], 1.0, 'Partial final dry')
near(last[23], Effect.late_cap(0.021), 'Tail spanning multiple render frames')
fx.close
puts 'PASS integer delay alignment at 44.1/48 kHz, frame boundaries and full/partial EOF tail'

fx = effect([], source_samples: 20)
values = frame(fx, [0.4, 0.8] * 20, 1000, 2)
values.each { |value| near(value, 0.6, 'Stereo downmix') }
assert(fx.output_channels(1, 48_000) == 2 && fx.output_channels(2, 48_000) == 2, 'Stereo output contract')
near(fx.latency_ms, 10.0, 'Host clock latency')
fx.close

fx = effect([echo_tap(0.010, 0.5, :door)])
frame(fx, [0.0] * 19 + [1.0])
foot = RIGHT.dup
pending = [echo_tap(0.003, 0.25)]
fx.configure(foot: foot, taps: pending, gain: 2.0)
foot[0] = 0.0
pending[0][:gain] = 50.0
values = frame(fx, [0.0] * 20)
assert(values.any? { |value| value.abs > 0.001 }, 'Configure interrupted current tail')
fx.reset
assert(frame(fx, [0.0] * 20).all? { |value| value.abs < 1e-9 }, 'Reset retained delay/filter history')
values = frame(fx, [1.0] + [0.0] * 19)
near(values[3], 0.5, 'Configure must copy inputs and activate on reset')
assert(engine.calls.last(2).all? { |call| call[1] == RIGHT }, 'Pending foot not applied at reset')
copy = fx.audio_clone
near(frame(copy, [1.0] + [0.0] * 19)[3], 0.5, 'Clone needs independent state')
copy.close
fx.close
fx.close
failure('Closed effect resurrected') { frame(fx, [0.0] * 20) }
puts 'PASS stereo, clock, configure/reset isolation, deep copy, clone and close'

taps = 10.times.map do |i|
  angle = i * Math::PI / 5
  echo_tap(0.001, (i + 1) / 10.0, :wall, [Math.sin(angle), 0.0, -Math.cos(angle)])
end
fx = effect(taps + [echo_tap(0.001, 0.0001)])
values = frame(fx, [1.0] + [0.0] * 19)
near(values[1], ((11 - Effect::MAX_TAPS)..10).sum / 10.0, 'Keep strongest taps, skip inaudible ones')
assert(engine.effects.size == Effect::MAX_TAPS + 1, 'Tap cap not enforced')
fx.close
fx = effect([echo_tap(0.001, 0.009)])
frame(fx, [0.0] * 20)
assert(engine.effects.size == 1, 'Below -40 dB tap allocated an effect')
fx.close

1000.times do |i|
  fx ||= Effect.new
  fx.configure(foot: DOWN, taps: [echo_tap(0.001, 0.95, i.even? ? :wall : :door)], gain: 2.0).reset
  frame(fx, [0.0] * 20)
  assert(engine.effects.size == 2, 'Configure/reset leaked handles')
end
fx.close
assert(engine.effects.empty?, 'Close leaked binaural effects after 1000 cycles')
engine.fail_after = 1
fx = effect([echo_tap(0.001)])
failure('Allocation failure ignored') { frame(fx, [0.0] * 20) }
assert(engine.effects.empty?, 'Partial setup failure leaked dry effect')
fx.close
engine.fail_after = nil
[Float::NAN, -0.1, 0.022].each do |delay|
  failure('Invalid delay accepted') { effect([echo_tap(delay)]) }
end
failure('Invalid source length accepted') { effect([], source_samples: 1.5) }
failure('Unknown material accepted') { effect([echo_tap(0.001, 1.0, :glass)]) }
puts 'PASS tap cap, quiet threshold, invalid inputs and zero leaked effects after 1000 reset cycles'

unless ENV['ELTEN_ROOT']
  puts 'NOT RUN native echo test: set ELTEN_ROOT and ELTEN_HOST_SOURCE for real BASS/Steam Audio'
  exit 0
end

Object.send(:remove_const, :Audio3DEffect)
require_relative '../../support/deathmatch_audio_native'
assert(Effect.available?, 'Native Steam Audio unavailable')

def native_decode(path)
  DeathmatchAudioNative.decode(path)
end

def native_render(pcm, rate, channels, foot, taps)
  fx = effect(taps, gain: 10.0**0.3, source_samples: pcm.bytesize / channels / 4, foot: foot)
  bytes = (rate * 0.02).to_i * channels * 4
  data = ''.b
  (0...pcm.bytesize).step(bytes) { |offset| data << fx.process(pcm.byteslice(offset, bytes), rate, channels) }
  data.unpack('e*')
ensure
  fx&.close
end

def energy(values) = values.sum { |value| value * value }

root = File.expand_path('../../..', __dir__)
asset = File.join(root, 'Audio/deathmatch_step_15_1.opus')
pcm, rate, channels = native_decode(asset)
[1.0, 4.0].each do |cells|
  height = 1.58
  distance = Math.sqrt((2.0 * cells * 0.35)**2 + height**2)
  delay = (distance - height) / 343.0
  reflection = [2.0 * cells * 0.35 / distance, -height / distance, 0.0]
  single = echo_tap(delay, 0.95 * height / distance, :wall, reflection)
  dry = native_render(pcm, rate, channels, DOWN, [])
  wet = native_render(pcm, rate, channels, DOWN, [single])
  echo = wet.each_with_index.map { |value, i| value - (dry[i] || 0.0) }
  reference = native_render(pcm, rate, channels, reflection, [])
  expected_db = 20 * Math.log10(10.0**0.3 * single[:gain])
  gain_db = 10 * Math.log10(energy(echo) / energy(reference))
  near(gain_db, expected_db, "#{cells}-cell geometric gain, direction-matched HRIR", 0.5)
  same = native_render(pcm, rate, channels, DOWN, [single.merge(position: DOWN)])
  same_echo = same.each_with_index.map { |value, i| value - (dry[i] || 0.0) }
  same_db = 10 * Math.log10(energy(same_echo) / energy(dry))
  near(same_db, expected_db, "#{cells}-cell echo/dry gain with equal HRTF", 0.5)
  puts "PASS native #{cells} cells: expected #{expected_db.round(4)} dB, same-HRTF #{same_db.round(4)}, physical direction-matched #{gain_db.round(4)}"
end

assets = Dir[File.join(root, 'Audio/deathmatch_step*.opus')].sort
assert(assets.size == 46, 'Missing own step/land calibration assets')
reference_energy = output_energy = 0.0
residuals = assets.map do |path|
  samples, sample_rate, sample_channels = native_decode(path)
  reference = energy(samples.unpack('e*')) * 2.0 / sample_channels
  output = [-0.05, 0.05].sum do |side|
    length = Math.sqrt(side**2 + 1.58**2 + 0.25**2)
    foot = [side / length, -1.58 / length, -0.25 / length]
    energy(native_render(samples, sample_rate, sample_channels, foot, []))
  end / 2.0
  reference_energy += reference
  output_energy += output
  10 * Math.log10(output / reference)
end
mean_db = 10 * Math.log10(output_energy / reference_energy)
near(mean_db, 0.0, 'Global dry trim over all 46 own step/land assets', 0.5)
puts "PASS native dry calibration: 46 assets, mean #{mean_db.round(6)} dB, residuals #{residuals.minmax.map { |db| db.round(6) }} dB"

native_engine = Audio3DEffect.engine(48_000, 20)
1000.times do |i|
  fx ||= Effect.new
  fx.configure(foot: DOWN, taps: [echo_tap(0.001, 0.95, i.even? ? :wall : :door)], gain: 2.0).reset
  fx.process("\0".b * 3840, 48_000, 1)
  assert(native_engine.instance_variable_get(:@effects).compact.size == 2, 'Native reset leaked binaural effects')
end
fx.close
assert(native_engine.instance_variable_get(:@effects).compact.empty?, 'Native close leaked effects')
puts 'PASS native Steam Audio: 1000 configure/reset cycles, zero live effects after close'
Audio3DEffect.free
Bass.free
