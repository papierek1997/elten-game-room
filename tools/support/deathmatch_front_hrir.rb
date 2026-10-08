require 'json'
require 'fileutils'
require 'digest'
require_relative '../../test/support/deathmatch_audio_native'
require_relative '../../lib/deathmatch/echo_geometry'
require_relative '../../lib/deathmatch/echo_effect'

module DeathmatchFrontHrir
  Map = Struct.new(:bounds, :walls)
  GRID = JSON.parse(File.read(File.join(__dir__, 'deathmatch_front_grid.json'))).fetch('calibration').freeze

  def self.response(position)
    engine = Audio3DEffect.engine(48000, 20)
    handle = engine.add_effect(1)
    engine.set_bilinear(handle, false)
    impulse = ([1.0] + [0.0] * 959).pack('e*')
    silence = "\0".b * 3840
    engine.process(handle, impulse, *position) + engine.process(handle, silence, *position) + engine.process(handle, silence, *position)
  ensure
    engine&.remove_effect(handle) if handle
  end

  def self.raised(position, elevation)
    x, y, z = position
    horizontal = Math.hypot(x, z)
    elevation *= Math::PI / 180.0
    return position if Math.atan2(y, horizontal) >= elevation || horizontal.zero?
    scale = Math.cos(elevation) / horizontal
    [x * scale, Math.sin(elevation), z * scale]
  end

  def self.store(output, position)
    pcm = response(position)
    hash = Digest::SHA256.hexdigest(pcm)
    unless @hashes[hash]
      File.binwrite(File.join(output, "#{hash}.f32"), pcm)
      @hashes[hash] = true
    end
    hash
  end

  def self.poses(output, step)
    GRID.fetch('distances').product(GRID.fetch('headings')).map do |distance, heading|
      map = Map.new([-100, -100, 100, 100], [[-100, distance, 100, distance + 1]])
      config = GameRoomDeathmatch::EchoGeometry.reflections(0, 0, heading, step, map: map, doors: nil)
      tap = config[:taps].first
      physical = tap && store(output, tap[:position])
      floors = tap && (-90..-20).map { |angle| store(output, raised(tap[:position], angle)) }
      {distance: distance, heading: heading, configuration: config,
        late_cap: tap && GameRoomDeathmatch::EchoEffect.late_cap(tap[:delay]),
        dry: store(output, config[:foot]), physical: physical, floors: floors}
    end
  end

  def self.run(output)
    FileUtils.mkdir_p(output)
    @hashes = {}
    matrix = [poses(output, 0), poses(output, 1)]
    File.write(File.join(output, 'poses.json'), JSON.generate(poses: matrix,
      output_gain: GameRoomDeathmatch::EchoEffect::OUTPUT_GAIN,
      cutoff_hz: GameRoomDeathmatch::EchoCompensation::CUTOFF_HZ))
    assets = Dir.glob('Audio/deathmatch_step*.opus').sort.to_h do |path|
      pcm, rate, channels = DeathmatchAudioNative.decode(path)
      raise 'Source format' unless rate == 48000 && channels == 1
      asset = File.basename(path, '.opus')
      File.binwrite(File.join(output, "#{asset}.f32"), pcm)
      [asset, Digest::SHA256.file(path).hexdigest]
    end
    File.write(File.join(output, 'sources.json'), JSON.pretty_generate(assets))
    puts "#{matrix.sum(&:size)} physical poses, 71 elevation floors, #{@hashes.size} distinct native responses, #{assets.size} sources"
  ensure
    Audio3DEffect.free
    Bass.free
  end
end
DeathmatchFrontHrir.run(File.expand_path(ARGV.fetch(0))) if $PROGRAM_NAME == __FILE__
