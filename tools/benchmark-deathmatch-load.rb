require 'json'
require 'digest'
require 'optparse'
require_relative '../lib/deathmatch/bot'
require_relative '../lib/deathmatch/audio'
require_relative '../lib/deathmatch/maps'
require_relative '../test/support/deathmatch_audio'

module DeathmatchLoadBenchmark
  STEP = 0.02
  SCENARIOS = {few: [2, 4, false], bots: [8, nil, false], presents: [8, 128, true]}.freeze

  class Profile
    attr_reader :rows

    def initialize
      @rows, @stack = {}, []
    end

    def record(name)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      frame = [0.0]
      @stack << frame
      yield
    ensure
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      @stack.pop
      @stack.last[0] += elapsed unless @stack.empty?
      row = (@rows[name] ||= {calls: 0, total_ms: 0.0, self_ms: 0.0})
      row[:calls] += 1
      row[:total_ms] += elapsed * 1000
      row[:self_ms] += (elapsed - frame[0]) * 1000
    end

    def wrap(klass, methods)
      profiler = self
      wrapper = Module.new
      methods.each do |method|
        name = "#{klass}##{method}"
        wrapper.define_method(method) do |*args, **kwargs, &block|
          profiler.record(name) { super(*args, **kwargs, &block) }
        end
      end
      klass.prepend(wrapper)
    end

    def install
      dm = GameRoomDeathmatch
      wrap(dm::Maps::Map, [:wall_distance, :walkable?])
      wrap(dm::Bot, [:input, :path_clear?, :advance_search])
      wrap(dm::Engine, [:step, :snapshot, :advance_weapons])
      wrap(dm::Presents, [:collect, :advance, :state])
      wrap(dm::Presents.singleton_class, [:decode])
      wrap(dm::Audio, [:update, :tick, :update_presents, :nearest_world, :mix_presents, :mix_doors, :update_aim])
      wrap(dm::Occlusion, [:units, :measure])
      wrap(dm::Doors, [:ray_distance])
    end
  end

  class Scenario
    def initialize(name, map_id, seed)
      @name, @time = name, 0.0
      seats, slots, @refill = SCENARIOS.fetch(name)
      source = GameRoomDeathmatch::Maps.fetch(map_id)
      @map = slots ? GameRoomDeathmatch::Maps::Map.new(source.data.merge(loot_header: slots.to_s)) : source
      @engine = GameRoomDeathmatch::Engine.new(player_count: seats, map: @map, seed: seed)
      @bots = (1...seats).to_h { |seat| [seat, GameRoomDeathmatch::Bot.new(seat, seed: seed + seat)] }
      @program = RadarProgramProbe.new
      @audio = GameRoomDeathmatch::Audio.new(@program, clock: -> { @time })
      @audio.map = @map
      @audio.load
      @engine.presents.advance(GameRoomDeathmatch::Presents::RESPAWN_TIME + STEP)
      @fill = @engine.presents.slots.map(&:dup)
      @samples = Hash.new { |hash, key| hash[key] = [] }
      @trace, @audio_trace = Digest::SHA256.new, Digest::SHA256.new
      @active = []
    end

    def time(bucket)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = yield
      @samples[bucket] << (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000
      result
    end

    def frame(record:)
      @time += STEP
      if @refill
        @engine.presents.slots.each_with_index { |item, i| @engine.presents.slots[i] = @fill[i].dup unless item.active }
      end
      inputs = time(:bot_input) { @bots.to_h { |seat, bot| [seat, bot.input(@engine, STEP)] } }
      time(:engine_step) { @engine.step(STEP, inputs: inputs) }
      snapshot = time(:snapshot) { @engine.snapshot }
      time(:snapshot_json) { JSON.generate(snapshot) }
      time(:audio_update_including_tick) { @audio.update(snapshot, viewer: 0, paused: false) }
      time(:audio_tick_only) { @audio.tick }
      return unless record
      @active << @engine.presents.slots.count(&:active)
      @trace << JSON.generate([inputs, snapshot])
      voices = @audio.instance_variable_get(:@present_sounds).map do |index, (sound, frequency, entry, due)|
        [index, frequency, entry, due, sound && [sound.volume, sound.pan, sound.frequency, sound.plays, sound.seeks]]
      end
      @audio_trace << JSON.generate(voices)
    end

    def run(frames, warmup)
      warmup.times { frame(record: false) }
      @samples.clear
      allocations = GC.stat(:total_allocated_objects)
      frames.times { frame(record: true) }
      allocated = GC.stat(:total_allocated_objects) - allocations
      buckets = @samples.transform_values { |values| summary(values) }
      total = @samples[:engine_step].each_index.map { |i| @samples.values.sum { |values| values[i] } }
      {scenario: @name, map: @map.id, map_size: [@map.width, @map.height], walls: @map.walls.length,
        seats: @engine.players.length, bots: @bots.length, slots: @engine.presents.slots.length,
        refill: @refill, active_presents_mean: @active.sum.fdiv(frames), frames: frames, warmup_frames: warmup,
        buckets: buckets, total: summary(total), allocations_per_frame_including_trace: allocated.fdiv(frames),
        engine_trace: @trace.hexdigest, present_audio_trace: @audio_trace.hexdigest}
    ensure
      @audio.close
    end

    def summary(values)
      {mean_ms: values.sum.fdiv(values.size), p95_ms: values.sort[(values.size * 0.95).ceil - 1]}
    end
  end

  def self.main
    options = {seconds: 20.0, profile_seconds: 2.0, warmup: 50, map: 'rtr_battle_field', seed: 81}
    OptionParser.new do |parser|
      parser.on('--seconds N', Float) { |value| options[:seconds] = value }
      parser.on('--profile-seconds N', Float) { |value| options[:profile_seconds] = value }
      parser.on('--warmup N', Integer) { |value| options[:warmup] = value }
      parser.on('--map ID') { |value| options[:map] = value }
      parser.on('--seed N', Integer) { |value| options[:seed] = value }
      parser.on('--output FILE') { |value| options[:output] = value }
      parser.on('--compare FILE') { |value| options[:compare] = value }
    end.parse!
    abort 'Invalid duration/warmup' unless options[:seconds].finite? && options[:seconds] >= STEP &&
      options[:profile_seconds].finite? && options[:profile_seconds] >= 0 && options[:warmup] >= 0
    rows = SCENARIOS.keys.map do |name|
      row = Scenario.new(name, options[:map], options[:seed]).run((options[:seconds] / STEP).round, options[:warmup])
      puts JSON.generate(row)
      row
    end
    result = {ruby: RUBY_DESCRIPTION, options: options, audio: 'RadarProgramProbe; no native DSP, device, UI or network',
      cadence: '50 Hz; audio update includes tick; additional tick separately measured; refill and trace outside buckets', rows: rows}
    if options[:profile_seconds] >= STEP
      profile = Profile.new
      profile.install
      Scenario.new(:presents, options[:map], options[:seed]).run((options[:profile_seconds] / STEP).round, 0)
      result[:profile] = profile.rows.sort_by { |_name, row| -row[:self_ms] }.to_h
      puts JSON.generate(profile: result[:profile])
    end
    if options[:compare]
      baseline = JSON.parse(File.read(options[:compare]))
      result[:identical] = rows.all? do |row|
        before = baseline.fetch('rows').find { |item| item['scenario'] == row[:scenario].to_s }
        before && [:engine_trace, :present_audio_trace].all? { |key| before.fetch(key.to_s) == row.fetch(key) }
      end
    end
    File.write(options[:output], JSON.pretty_generate(result) + "\n") if options[:output]
    abort 'Behaviour trace changed' if result[:identical] == false
  end
end

DeathmatchLoadBenchmark.main if $PROGRAM_NAME == __FILE__
