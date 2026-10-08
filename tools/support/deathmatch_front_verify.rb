require_relative '../probe-deathmatch-front'
require_relative '../../lib/deathmatch/echo_geometry'
require_relative '../../lib/deathmatch/echo_effect'

module DeathmatchFrontVerify
  def self.compare(asset, pcm, distance, heading, step, strength)
    config = DeathmatchFrontProbe.scene(:front, distance, step, heading)
    renders = %w[physical current].map do |mode|
      audio, metadata = DeathmatchFrontProbe.render(pcm, config, asset, mode: mode, strength: strength)
      [audio.unpack('e*').map(&:abs).max * 0.65 * 0.48, metadata[:effective_gains]]
    end
    before, after = renders.map(&:first)
    {asset: asset, distance: distance, heading: heading, step: step, strength_db: strength,
      before: before, after: after, gains_equal: renders[0][1] == renders[1][1],
      gains_bounded: renders[0][1].zip(renders[1][1]).all? { |a, b| b && b >= a - 1e-9 && b <= a * 10**(4 / 20.0) + 1e-9 },
      new_clipping: before <= 1 && after > 1 + 1e-6,
      worsened_clipping: before > 1 && after > before + 1e-6}
  end

  def self.check(rows, output)
    failures = rows.select { |row| row[:new_clipping] || row[:worsened_clipping] || !row[:gains_bounded] }
    File.write(output, JSON.pretty_generate(rows: rows, count: rows.size, failures: failures))
    raise "#{failures.size}/#{rows.size} frontal peak regressions: #{output}" unless failures.empty?
    raise 'Native handle leak' unless Audio3DEffect.engine(48000, 20).instance_variable_get(:@effects).compact.empty?
    puts "PASS #{rows.size} native frontal clipping/gain checks: #{output}"
  end

  def self.offgrid(output, assets = GameRoomDeathmatch::EchoCompensation::AMOUNTS.keys)
    grid = JSON.parse(File.read(File.join(__dir__, 'deathmatch_front_grid.json'))).fetch('offgrid')
    known = GameRoomDeathmatch::EchoCompensation::AMOUNTS.keys
    raise 'Unknown or duplicated asset selection' unless (assets - known).empty? && assets.uniq == assets && !assets.empty?
    rows = assets.flat_map do |asset|
      pcm, rate, channels = DeathmatchAudioNative.decode(File.join(DeathmatchFrontProbe::ROOT, 'Audio', "#{asset}.opus"))
      raise 'Source format' unless rate == 48000 && channels == 1
      result = grid.fetch('distances').product(grid.fetch('headings'), [0, 1], [0, 3, 6, 9, 12]).map do |pose|
        compare(asset, pcm, *pose)
      end
      puts "#{asset}: #{result.size} off-grid native pose/strength pairs"
      result
    end
    check(rows, output)
  ensure
    Audio3DEffect.free
    Bass.free
  end

  def self.regressions(output)
    rows = {'deathmatch_step_13_1' => [12], 'deathmatch_step_22_1' => [9, 12],
      'deathmatch_step_5_1' => [12]}.flat_map do |asset, strengths|
      pcm, rate, channels = DeathmatchAudioNative.decode(File.join(DeathmatchFrontProbe::ROOT, 'Audio', "#{asset}.opus"))
      raise 'Source format' unless rate == 48000 && channels == 1
      [0.36, 0.4].product([-15, -10, 10, 15], [0, 1], strengths).map do |distance, heading, step, strength|
        compare(asset, pcm, distance, heading, step, strength)
      end
    end
    check(rows, output)
  ensure
    Audio3DEffect.free
    Bass.free
  end

  def self.normal(output, near_only: false)
    random = Random.new(5049)
    poses = [0.36, 0.4, 0.625, 1, 1.5, 2, 3, 4, 6].product([0, -4.75, 4.75], [0, 1], [0, 3, 6, 9, 12])
    poses += Array.new(32) do |index|
      range = index % 3 == 0 ? (0.35..1.0) : (index % 3 == 1 ? (1.0..2.0) : (2.0..12.0))
      [random.rand(range), random.rand(-5.0..5.0), random.rand(2), random.rand(0.0..12.0)]
    end
    poses += [0.8, 0.9, 0.975].product([0, -3, 3], [0, 1], [6, 12])
    poses.select! { |pose| pose[0] < 1 } if near_only
    rows = GameRoomDeathmatch::EchoFront::PROFILES.keys.flat_map do |asset|
      pcm, rate, channels = DeathmatchAudioNative.decode(File.join(DeathmatchFrontProbe::ROOT, 'Audio', "#{asset}.opus"))
      raise 'Source format' unless rate == 48000 && channels == 1
      result = poses.map { |pose| compare(asset, pcm, *pose) }
      puts "#{asset}: #{result.size} normal/transition native pose/strength pairs"
      result
    end
    check(rows, output)
  ensure
    Audio3DEffect.free
    Bass.free
  end

  def self.verify(asset, pcm, row)
    config = JSON.parse(JSON.generate(row.fetch('pose').fetch('configuration')), symbolize_names: true)
    config[:taps].each do |tap|
      tap[:material] = tap[:material].to_sym
      tap.delete(:normal)
    end
    results = %w[physical current].map do |mode|
      audio, metadata = DeathmatchFrontProbe.render(pcm, config, asset, mode: mode, strength: row.fetch('strength_db'))
      [audio.unpack('e*').map(&:abs).max * 0.65 * 0.48, metadata[:effective_gains]]
    end
    before, after = results.map(&:first)
    raise "Gain changed for #{asset}" unless results[0][1] == results[1][1]
    raise "New/worsened clipping for #{asset}: #{before} -> #{after}" if after > [1, before].max + 1e-6
    error = [(before - row.fetch('baseline_peak')).abs, (after - row.fetch('peak')).abs].max
    raise "Prediction differs from production for #{asset}: #{error}" if error > 0.00003
    pose = row.fetch('pose')
    final = compare(asset, pcm, pose.fetch('distance'), pose.fetch('heading'), pose.fetch('step'), row.fetch('strength_db'))
    raise "Final frontal presentation regressed: #{final}" if final[:new_clipping] || final[:worsened_clipping] || !final[:gains_bounded]
    {asset: asset, strength_db: row.fetch('strength_db'), floor: row.fetch('floor'),
      pose: row.fetch('pose').slice('distance', 'heading', 'step'), before: before, after: after,
      native_peak_error: error, effective_gains: results[0][1], final_presentation: final}
  end

  def self.run(input, output)
    report = JSON.parse(File.read(input))
    rows = report.fetch('assets').flat_map do |asset, data|
      path = File.join(DeathmatchFrontProbe::ROOT, 'Audio', "#{asset}.opus")
      raise "Stale source: #{asset}" unless Digest::SHA256.file(path).hexdigest == data.fetch('source_sha256')
      pcm, rate, channels = DeathmatchAudioNative.decode(path)
      raise 'Source format' unless rate == 48000 && channels == 1
      data.fetch('verification_cases').map { |row| verify(asset, pcm, row) }
    end
    File.write(output, JSON.pretty_generate(rows: rows, count: rows.size,
      max_error: rows.map { |row| row[:native_peak_error] }.max))
    raise 'Both foot configurations must be verified' unless rows.map { |row| row[:pose]['step'] }.uniq.sort == [0, 1]
    raise 'Native handle leak' unless Audio3DEffect.engine(48000, 20).instance_variable_get(:@effects).compact.empty?
    puts "PASS #{rows.size} native limiting-pose checks, including both foot configurations and every strength setting"
  ensure
    Audio3DEffect.free
    Bass.free
  end
end
if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  if ARGV[0] == '--regressions'
    DeathmatchFrontVerify.regressions(ARGV.fetch(1))
  elsif ARGV[0] == '--normal'
    DeathmatchFrontVerify.normal(ARGV.fetch(1))
  elsif ARGV[0] == '--near-normal'
    DeathmatchFrontVerify.normal(ARGV.fetch(1), near_only: true)
  elsif ARGV[0] == '--offgrid'
    if ARGV[2]
      DeathmatchFrontVerify.offgrid(ARGV.fetch(1), ARGV[2].split(','))
    else
      DeathmatchFrontVerify.offgrid(ARGV.fetch(1))
    end
  else
    DeathmatchFrontVerify.run(ARGV.fetch(0), ARGV.fetch(1))
  end
end
