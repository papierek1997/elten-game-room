class SoundEffect; end
require_relative '../../../lib/deathmatch/echo_compensation'
require_relative '../../../lib/deathmatch/echo_effect'

class LateEchoEngine
  def add_effect(*) = 1
  def remove_effect(*) = nil
  def set_bilinear(*) = nil
  def process(_handle, audio, *) = audio.unpack('e*').flat_map { |value| [value, value] }.pack('e*')
end

class Audio3DEffect
  def self.engine(*) = @engine ||= LateEchoEngine.new
end

def assert(value, message)
  raise message unless value
end

Effect = GameRoomDeathmatch::EchoEffect
FOOT = [0.0, -1.0, 0.0].freeze
impulse = ([1.0] + [0.0] * 1499).pack('e*')

def echo_peak(impulse, delay, gain, strength_db)
  fx = Effect.new
  tap = {delay: delay, gain: gain, position: [1.0, -0.3, 0.0], material: :wall}
  fx.configure(foot: FOOT, taps: [tap], gain: 10**(strength_db / 20.0), source_samples: impulse.bytesize / 4).reset
  out = ''.b
  (0...impulse.bytesize).step(960 * 4) { |offset| out << fx.process(impulse.byteslice(offset, 960 * 4), 48_000, 1) }
  samples = out.unpack('e*')
  index = (delay * 48_000).round * 2
  samples[index].abs / Effect::OUTPUT_GAIN
ensure
  fx&.close
end

near = echo_peak(impulse, 0.0013, 0.74, 12)
assert((near - 0.74 * 10**(12 / 20.0)).abs < 1e-4, "A near wall echo lost the user's echo strength: #{near}")
late = echo_peak(impulse, 0.009, 0.324, 12)
assert(late < 0.6, "A 9 ms echo at +12 dB is still louder than the footstep itself: #{late}")
far = echo_peak(impulse, 0.0197, 0.18, 12)
assert(far <= 10**(-12 / 20.0) + 1e-6, "A 20 ms echo is not held at least 12 dB under the footstep: #{far}")
default_far = echo_peak(impulse, 0.009, 0.324, 6)
assert(default_far < 0.65, "Default +6 dB late echo too loud: #{default_far}")
assert((Effect.late_cap(0.001) - 10**(12 / 20.0)).abs < 1e-9 && Effect.late_cap(0.05) == 10**(-12 / 20.0), 'Late cap endpoints changed')
caps = (0..200).map { |i| Effect.late_cap(i * 0.0001) }
assert(caps.each_cons(2).all? { |a, b| b <= a + 1e-12 }, 'Late cap must never grow with delay')
puts 'PASS late wall echoes are held under the footstep (no separate side step), near echoes keep the full echo strength'
