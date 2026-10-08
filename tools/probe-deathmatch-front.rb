require 'json'
require 'fileutils'
require 'digest'
require 'optparse'
require_relative '../test/support/deathmatch_audio_native'

if $PROGRAM_NAME == __FILE__
  options = {code: File.expand_path('..', __dir__), mode: 'current', strength: 6, peaks: false, strength_sweep: false, grid: 'calibration'}
  $stdout.sync = true
  OptionParser.new do |parser|
    parser.on('--output PATH') { |v| options[:output] = File.expand_path(v) }
    parser.on('--code PATH') { |v| options[:code] = File.expand_path(v) }
    parser.on('--mode MODE', %w[current raw physical]) { |v| options[:mode] = v }
    parser.on('--strength DB', Float) { |v| options[:strength] = v }
    parser.on('--peaks') { options[:peaks] = true }
    parser.on('--strength-sweep') { options[:peaks] = options[:strength_sweep] = true }
    parser.on('--grid GRID', %w[calibration offgrid]) { |v| options[:grid] = v }
    parser.on('--assets LIST') { |v| options[:assets] = v.split(',') }
  end.parse!
  abort 'Pass --output' unless options[:output]
  %w[echo_geometry echo_effect maps doors].each { |name| require File.join(options[:code], 'lib/deathmatch', name) }
end

module DeathmatchFrontProbe
  ROOT = File.expand_path('..', __dir__)
  Map = Struct.new(:bounds, :walls)
  DISTANCES = [6, 4, 3, 2, 1.5, 1].freeze

  def self.scene(kind, distance, step, heading = 0)
    front = [-100, distance, 100, distance + 1]
    left = [-distance - 1, -100, -distance, 100]
    right = [distance, -100, distance + 1, 100]
    walls = {front: [front], left: [left], right: [right], corridor: [left, right],
      end: [front, left, right], open: []}.fetch(kind)
    map = Map.new([-100, -100, 100, 100], walls)
    GameRoomDeathmatch::EchoGeometry.reflections(0, 0, heading, step, map: map, doors: nil)
  end

  def self.render(pcm, config, asset, options)
    effect = GameRoomDeathmatch::EchoEffect
    args = {brightness: GameRoomDeathmatch::EchoCompensation.for(asset)}
    if effect.instance_method(:configure).parameters.any? { |_, name| name == :front_profile }
      args[:front_profile] = options[:mode] == 'current' ? asset : nil
    end
    if options[:mode] == 'raw'
      config = config.merge(taps: config[:taps].map { |tap| tap.merge(position: GameRoomDeathmatch::EchoFront.raised(tap[:position])) })
    end
    gain = 10**(options[:strength] / 20.0)
    fx = effect.new.configure(**config, gain: gain, source_samples: pcm.bytesize / 4, **args).reset
    output = (0...pcm.bytesize).step(3840).map { |offset| fx.process(pcm.byteslice(offset, 3840), 48000, 1) }.join
    metadata = {requested_gain: gain, taps: fx.instance_variable_get(:@groups).flatten,
      effective_gains: fx.instance_variable_get(:@groups).flatten.map { |tap| fx.send(:tap_gain, tap) }}
    [output, metadata]
  ensure
    fx&.close
  end

  def self.save(directory, name, pcm, config, asset, options)
    FileUtils.mkdir_p(directory)
    dry, = render(pcm, config.merge(taps: []), asset, options)
    wet, rendered = render(pcm, config, asset, options)
    File.binwrite(File.join(directory, "#{name}-dry.f32"), dry)
    File.binwrite(File.join(directory, "#{name}-wet.f32"), wet)
    {asset: asset, case: name, configuration: config, rendered: rendered}
  end

  def self.approach(asset, pcm, options)
    step = asset[-1].to_i - 1
    directory = File.join(options[:output], asset)
    rows = DISTANCES.map do |distance|
      config = scene(:front, distance, step)
      raise 'Expected one front wall' unless config[:taps].size == 1 && config[:taps][0][:position][2] < 0
      save(directory, distance.to_s, pcm, config, asset, options)
    end
    return rows if options[:mode] == 'raw'
    [:left, :right, :corridor, :end, :open].each do |kind|
      rows << save(directory, kind.to_s, pcm, scene(kind, 2, step), asset, options)
    end
    map_id = asset.start_with?('deathmatch_step_12_') ? 'rtr_arena' : 'rtr_clocktower' if
      asset.start_with?('deathmatch_step_12_', 'deathmatch_step_6_')
    if map_id
      map = GameRoomDeathmatch::Maps.fetch(map_id)
      DISTANCES.each do |distance|
        listener = map_id == 'rtr_arena' ? [150, 29.5 - distance, 0] : [16, 175.5 + distance, 180]
        tile = map_id == 'rtr_arena' ? 12 : 6
        raise 'Wrong real floor' unless map.walkable?(*listener.first(2)) && map.surface_at(*listener.first(2)) == tile
        config = GameRoomDeathmatch::EchoGeometry.reflections(*listener, step, map: map, doors: GameRoomDeathmatch::Doors.new(map))
        raise 'Real map must have one front wall' unless config[:taps].size == 1 && config[:taps][0][:position][2] < -0.1 && config[:taps][0][:position][0].abs < 0.12
        rows << save(directory, "#{map_id}-#{distance}", pcm, config, asset, options).merge(listener: listener)
      end
    end
    rows
  end

  def self.peak_sweep(asset, pcm, options)
    step = asset[-1].to_i - 1
    grid = JSON.parse(File.read(File.join(__dir__, 'support/deathmatch_front_grid.json'))).fetch(options.fetch(:grid))
    strengths = options[:strength_sweep] ? [3, 6, 9, 12] : [12]
    grid.fetch('distances').product(grid.fetch('headings'), strengths).map do |distance, heading, strength|
      config = scene(:front, distance, step, heading)
      wet, rendered = render(pcm, config, asset, options.merge(strength: strength))
      positions = rendered[:taps].map { |tap| tap[:position] }
      {distance: distance, heading: heading, strength_db: strength,
        peak: wet.unpack('e*').map(&:abs).max * 0.65 * 0.48,
        requested_gain: rendered[:requested_gain],
        effective_gains: rendered[:effective_gains],
        taps: config[:taps].size, changed: positions != config[:taps].map { |tap| tap[:position] } ||
          rendered[:taps].map { |tap| tap[:gain] } != config[:taps].map { |tap| tap[:gain] }}
    end
  end

  def self.run(options)
    rows, peaks = [], {}
    assets = Dir.glob(File.join(ROOT, 'Audio/deathmatch_step*.opus')).sort
    if options[:assets]
      assets.select! { |path| options[:assets].include?(File.basename(path, '.opus')) }
      raise 'Unknown or duplicated asset selection' unless assets.size == options[:assets].size
    end
    hashes = assets.to_h { |path| [File.basename(path, '.opus'), Digest::SHA256.file(path).hexdigest] }
    assets.each do |path|
      asset = File.basename(path, '.opus')
      pcm, rate, channels = DeathmatchAudioNative.decode(path)
      raise 'Unexpected source format' unless rate == 48000 && channels == 1
      rows.concat(approach(asset, pcm, options))
      peaks[asset] = peak_sweep(asset, pcm, options) if options[:peaks]
      puts "#{asset}: #{peaks[asset]&.size || 0} native peak poses"
    end
    paths = Dir.glob(File.join(options[:code], 'lib/deathmatch/echo*.rb'))
    report = {options: options, rows: rows, peaks: peaks, sources: hashes,
      frontal_profiles: defined?(GameRoomDeathmatch::EchoFront::PROFILES) ? GameRoomDeathmatch::EchoFront::PROFILES : nil,
      frontal_balance_db: defined?(GameRoomDeathmatch::EchoFront::BOOST_DB) ? GameRoomDeathmatch::EchoFront::BOOST_DB : nil,
      frontal_strength_step_db: defined?(GameRoomDeathmatch::EchoFront::PROFILE_STEP_DB) ? GameRoomDeathmatch::EchoFront::PROFILE_STEP_DB : nil,
      code_hashes: paths.to_h { |path| [File.basename(path), Digest::SHA256.file(path).hexdigest] },
      host: ENV.fetch('ELTEN_HOST_SOURCE'), dll_root: ENV.fetch('ELTEN_ROOT')}
    File.write(File.join(options[:output], 'index.json'), JSON.pretty_generate(report))
    puts JSON.generate(assets: hashes.size, rows: rows.size, peaks: peaks.values.sum(&:size))
  ensure
    Audio3DEffect.free
    Bass.free
  end
end
DeathmatchFrontProbe.run(options) if $PROGRAM_NAME == __FILE__
