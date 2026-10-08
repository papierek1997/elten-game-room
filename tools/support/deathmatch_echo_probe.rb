require 'json'
request = JSON.parse(File.read(ARGV.fetch(0), encoding: 'UTF-8')) if $PROGRAM_NAME == __FILE__
native = request && request['native']
require_relative '../../test/support/deathmatch_audio_native' if native
class SoundEffect; end unless defined?(SoundEffect)
require_relative '../../lib/deathmatch/echo_geometry'
require_relative '../../lib/deathmatch/echo_effect'

module DeathmatchEchoProbe
  Map = Struct.new(:bounds, :walls)

  class IdentityEngine
    def initialize
      @next = 0
    end

    def add_effect(_channels)
      @next += 1
    end

    def set_bilinear(*) = nil
    def remove_effect(*) = nil
    def process(_handle, audio, *) = audio.unpack('e*').flat_map { |value| [value, value] }.pack('e*')
  end

  SCENES = [['side1', 0, 1], ['side2', 0, 2], ['side4', 0, 4], ['front1', 1, 1], ['front3', 1, 3]].freeze

  def self.scenes(step, definitions = SCENES)
    definitions.to_h do |name, axis, distance|
      wall = axis.zero? ? [-distance - 1, -100, -distance, 100] : [-100, distance, 100, distance + 1]
      map = Map.new([-100, -100, 100, 100], [wall])
      [name, GameRoomDeathmatch::EchoGeometry.reflections(0, 0, 0, step, map: map, doors: nil)]
    end
  end

  def self.render(pcm, configuration, gain, brightness: 0.0)
    effect = GameRoomDeathmatch::EchoEffect.new.configure(**configuration, gain: gain,
      source_samples: pcm.bytesize / 4, brightness: brightness).reset
    output = ''.b
    (0...pcm.bytesize).step(3840) do |offset|
      output << effect.process(pcm.byteslice(offset, 3840), 48_000, 1)
    end
    output
  ensure
    effect&.close
  end
end

class Audio3DEffect
  def self.engine(*) = @engine ||= DeathmatchEchoProbe::IdentityEngine.new
end unless native

if $PROGRAM_NAME == __FILE__
  metadata = {}
  request.fetch('assets').each do |entry|
    asset = entry.fetch('asset')
    if native
      pcm, rate, channels = DeathmatchAudioNative.decode(entry.fetch('source'))
      raise 'Native probe requires mono 48 kHz steps' unless rate == 48_000 && channels == 1
    else
      pcm = File.binread(entry.fetch('input'))
    end
    configurations = DeathmatchEchoProbe.scenes(entry.fetch('step'), entry.fetch('scenes', DeathmatchEchoProbe::SCENES))
    metadata[asset] = configurations
    configurations.each do |name, configuration|
      directory = entry.fetch('output')
      File.binwrite(File.join(directory, "#{name}-dry.f32"), DeathmatchEchoProbe.render(pcm, configuration.merge(taps: []), request.fetch('gain')))
      File.binwrite(File.join(directory, "#{name}-before.f32"), DeathmatchEchoProbe.render(pcm, configuration, request.fetch('gain')))
      amount = entry.fetch('brightness') { GameRoomDeathmatch::EchoCompensation.for(asset) }
      File.binwrite(File.join(directory, "#{name}-after.f32"), DeathmatchEchoProbe.render(pcm, configuration, request.fetch('gain'), brightness: amount))
    end
  end
  puts JSON.generate(scenes: metadata, amounts: GameRoomDeathmatch::EchoCompensation::AMOUNTS)
  if native
    Audio3DEffect.free
    Bass.free
  end
end
