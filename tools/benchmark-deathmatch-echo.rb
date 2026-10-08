require 'json'
require 'digest'
require 'fileutils'
require_relative '../test/support/deathmatch_audio_native'
require_relative '../lib/deathmatch/echo_effect'

Effect = GameRoomDeathmatch::EchoEffect
ROOT = File.expand_path('..', __dir__)
WARMUP = 1000
FRAMES = 500
FOOT = [0.0, -1.0, 0.0].freeze

def percentile(values, fraction) = values.sort[(values.size * fraction).ceil - 1]

def measure(frames, frequency, channels, material, brightness, asset, count = Effect::MAX_TAPS)
  taps = count.times.map do |index|
    angle = index * Math::PI / 4.0
    {delay: 0.00005 + index * 0.00299, gain: 0.8 / (index + 1),
      position: [Math.sin(angle) * 0.8, -0.6, -Math.cos(angle) * 0.8],
      normal: [0.0, 0.0, -1.0],
      material: material == :mixed ? (index.even? ? :wall : :door) : material, frontal: true, distance: 1.0}
  end
  fx = Effect.new.configure(foot: FOOT, taps: taps, gain: 10**0.3, brightness: brightness,
    front_profile: asset).reset
  WARMUP.times { |i| fx.process(frames[i % frames.size], frequency, channels) }
  times = []
  allocations = GC.stat(:total_allocated_objects)
  cpu_start = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
  FRAMES.times do |i|
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    fx.process(frames[i % frames.size], frequency, channels)
    times << (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000
  end
  cpu = (Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - cpu_start) * 1000 / FRAMES
  {material: material, brightness: brightness, asset: asset, all_taps_frontal: true,
    taps: taps.size, native_handles: fx.instance_variable_get(:@handles).size,
    median_ms: percentile(times, 0.5), p95_ms: percentile(times, 0.95), cpu_mean_ms: cpu,
    allocations_per_frame: (GC.stat(:total_allocated_objects) - allocations).to_f / FRAMES,
    passed: percentile(times, 0.95) <= 6.0 && fx.instance_variable_get(:@handles).size == count + 1}
ensure
  fx&.close
end

begin
  abort 'Native Steam Audio unavailable' unless Effect.available?
  profile = GameRoomDeathmatch::EchoCompensation::AMOUNTS.max_by(&:last)
  pcm, frequency, channels = DeathmatchAudioNative.decode(File.join(ROOT, 'Audio', "#{profile.first}.opus"))
  bytes = (frequency * 0.020).to_i * channels * 4
  frames = (0...pcm.bytesize).step(bytes).map { |offset| pcm.byteslice(offset, bytes).ljust(bytes, "\0") }
  result = {ruby: RUBY_DESCRIPTION, host: ENV.fetch('ELTEN_HOST_SOURCE'), dll_root: ENV.fetch('ELTEN_ROOT'),
    device: 0, asset: profile.first, frequency: frequency, channels: channels, warmup: WARMUP, frames: FRAMES,
    files: %w[lib/deathmatch/echo_effect.rb lib/deathmatch/echo_compensation_data.rb
      lib/deathmatch/echo_front.rb lib/deathmatch/echo_front_balance_data.rb].to_h do |file|
      [file, Digest::SHA256.file(File.join(ROOT, file)).hexdigest]
    end,
    rows: []}
  [:wall, :mixed, :door].each do |material|
    [0.0, profile.last].each do |brightness|
      row = measure(frames, frequency, channels, material, brightness, profile.first)
      result[:rows] << row
      puts JSON.generate(row)
    end
  end
  row = measure(frames, frequency, channels, :wall, profile.last, profile.first, 1)
  result[:rows] << row
  puts JSON.generate(row)
  balanced = GameRoomDeathmatch::EchoFront::BOOST_DB.max_by(&:last).first
  pcm, frequency, channels = DeathmatchAudioNative.decode(File.join(ROOT, 'Audio', "#{balanced}.opus"))
  frames = (0...pcm.bytesize).step(bytes).map { |offset| pcm.byteslice(offset, bytes).ljust(bytes, "\0") }
  row = measure(frames, frequency, channels, :wall, GameRoomDeathmatch::EchoCompensation.for(balanced), balanced, 1)
  result[:rows] << row
  puts JSON.generate(row)
  result[:remaining_effects] = Audio3DEffect.engine(frequency, 20).instance_variable_get(:@effects).compact.size
  result[:passed] = result[:rows].all? { |row| row[:passed] } && result[:remaining_effects].zero?
  destination = ARGV[0] || File.join(ROOT, 'tmp/echo-floors/native-cpu.json')
  FileUtils.mkdir_p(File.dirname(destination))
  File.write(destination, JSON.pretty_generate(result) + "\n")
  exit(result[:passed] ? 0 : 2)
ensure
  Audio3DEffect.free
  Bass.free
end
