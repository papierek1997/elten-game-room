require_relative 'probe-deathmatch-front'
require_relative '../lib/deathmatch/echo_geometry'
require_relative '../lib/deathmatch/echo_effect'

module DeathmatchFrontBalanceProbe
  module Unboosted
    def apply(taps, asset, strength = 1.0)
      result = super
      result.each_with_index.map { |tap, index| tap.merge(gain: taps[index][:gain]) }
    end
  end

  def self.run(output, unboosted: false)
    FileUtils.mkdir_p(output)
    GameRoomDeathmatch::EchoFront.singleton_class.prepend(Unboosted) if unboosted
    rows = []
    sources = {}
    GameRoomDeathmatch::EchoFront::PROFILES.each_key do |asset|
      path = File.join(DeathmatchFrontProbe::ROOT, 'Audio', "#{asset}.opus")
      sources[asset] = Digest::SHA256.file(path).hexdigest
      pcm, rate, channels = DeathmatchAudioNative.decode(path)
      raise 'Source format' unless rate == 48000 && channels == 1
      directory = File.join(output, asset)
      FileUtils.mkdir_p(directory)
      [6, 4, 3, 2, 1.5, 1].product([0, 1]).each do |distance, step|
        config = DeathmatchFrontProbe.scene(:front, distance, step)
        dry, = DeathmatchFrontProbe.render(pcm, config.merge(taps: []), asset, mode: 'current', strength: 6)
        wet, metadata = DeathmatchFrontProbe.render(pcm, config, asset, mode: 'current', strength: 6)
        name = "#{distance}-#{step}"
        File.binwrite(File.join(directory, "#{name}-dry.f32"), dry)
        File.binwrite(File.join(directory, "#{name}-wet.f32"), wet)
        rows << {asset: asset, distance: distance, step: step, case: name, rendered: metadata}
      end
    end
    File.write(File.join(output, 'index.json'), JSON.pretty_generate(sources: sources, rows: rows,
      unboosted: unboosted, strength_db: 6, mix: 0.65 * 0.48,
      host: ENV.fetch('ELTEN_HOST_SOURCE'), dll_root: ENV.fetch('ELTEN_ROOT'),
      code_hashes: Dir.glob(File.join(DeathmatchFrontProbe::ROOT, 'lib/deathmatch/echo_*.rb')).to_h { |p| [File.basename(p), Digest::SHA256.file(p).hexdigest] }))
    raise 'Native handle leak' unless Audio3DEffect.engine(48000, 20).instance_variable_get(:@effects).compact.empty?
    puts "PASS #{rows.size} normal approach renders, both feet, #{sources.size} sources, unboosted=#{unboosted}"
  ensure
    Audio3DEffect.free
    Bass.free
  end
end

if $PROGRAM_NAME == __FILE__
  DeathmatchFrontBalanceProbe.run(File.expand_path(ARGV.fetch(0)), unboosted: ARGV.include?('--unboosted'))
end
