require 'open3'
require 'rbconfig'
class SoundEffect; end
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../support/deathmatch_audio'

def assert(value, message)
  raise message unless value
end

class Audio3DEffect
  class << self
    attr_accessor :ready
    def engine(_frequency, _frame_ms) = ready
  end
end
Audio3DEffect.ready = true

module EchoIntegrationTest
  module EffectObservation
    def configuration = instance_variable_get(:@current)
  end

  module Geometry
    class << self
      attr_accessor :calls
    end
    self.calls = []
    def reflections(x, y, heading, step, map:, doors:)
      Geometry.calls << [x, y, heading, step, map, doors&.state]
      super
    end
  end

  class Sound < RadarSoundProbe
    attr_reader :effects, :restarts
    attr_accessor :effect_buffer, :length
    def initialize
      super
      @effects, @restarts = [], []
      @length = 25_608 / 48_000.0
    end
    def effect_add(effect) = @effects << effect
    def position=(value)
      @restarts << @effects.map(&:configuration)
      super
    end
    def stop
      @effects.each(&:reset)
      @restarts << @effects.map(&:configuration)
    end
    def close
      @effects.each(&:close)
      super
    end
  end

  class Program < RadarProgramProbe
    attr_accessor :preferences, :hrtf
    def initialize
      super
      @preferences, @hrtf = {'echo' => true, 'echo_strength' => 6}, false
    end
    def create_sound_from_asset(asset, loop:)
      sound = Sound.new
      @sounds << [asset, loop, sound]
      sound
    end
    private
    def deathmatch_preferences = @preferences
    def deathmatch_hrtf? = @hrtf
  end

  def self.snapshot(number, kind: 'step', seat: 0, doors: '0', listener: [4.0, 4.0, 90.0])
    {'p' => [[*listener, 100, 12, 0, 0, 0, 0, 0], [7.0, 4.0, 0.0, 100, 12, 0, 0, 0, 0, 0]],
      'fx' => [[number, kind, seat, 3.0, 3.0, nil]], 'd' => doors}
  end

  def self.voice(audio, seat = 0)
    audio.instance_variable_get(:@sounds)[[seat, 'deathmatch_step_20_2']]
  end
end

GameRoomDeathmatch::EchoGeometry.singleton_class.prepend(EchoIntegrationTest::Geometry)
GameRoomDeathmatch::EchoEffect.prepend(EchoIntegrationTest::EffectObservation)
begin
  include EchoIntegrationTest
  map = GameRoomDeathmatch::Maps::Map.new(id: 'echo_integration', name: 'Echo integration', width: 20, height: 20,
    tile_runs: [['1', 400]], doors: [{x: 6, y: 4, label: 'door'}], ambient: [], entities: [], warnings: [])
  program = Program.new
  audio = GameRoomDeathmatch::Audio.new(program)
  audio.map = map
  audio.load
  audio.update(EchoIntegrationTest.snapshot(1), viewer: 0, paused: false)
  own = EchoIntegrationTest.voice(audio)
  assert(own.effects.length == 1 && own.effects.first.is_a?(GameRoomDeathmatch::EchoEffect),
    'Own step did not attach exactly one production echo effect')
  config = own.effects.first.configuration
  assert(own.restarts == [[config]] && config[:taps].any? { |tap| tap[:material] == :door },
    'Own step was restarted before configuring geometry')
  assert(config[:foot][0] > 0 && config[:foot][1] < 0 && config[:foot][2] < 0,
    'Real foot direction did not reach the effect in host coordinates')
  assert(own.seeks.zero? && own.effect_buffer == :interactive, 'Echo stream needs bounded buffering and a full stop/restart')
  assert(Geometry.calls.last == [4.0, 4.0, 90.0, 1, map, '0'], 'Echo did not use current listener and door state')
  assert((config[:gain] - 10**(6 / 20.0)).abs < 1e-9, 'Echo strength is not converted from dB')
  assert(config[:source_samples] == 25_608, 'Echo did not receive the source length in samples')
  assert(config[:brightness] == GameRoomDeathmatch::EchoCompensation.for('deathmatch_step_20_2') && config[:brightness].zero?,
    'Fallback recording did not receive its asset-specific wall compensation')
  assert(own.pan.zero? && own.frequency == 48_000 && (own.volume - 0.65 * 0.48).abs < 1e-9,
    'Echo changed the v7 own-step stream mix')
  audio.update(EchoIntegrationTest.snapshot(3, doors: '1', listener: [5.0, 4.0, 180.0]), viewer: 0, paused: false)
  assert(EchoIntegrationTest.voice(audio).equal?(own) && own.effects.length == 1 && own.plays == 2,
    'Repeated step allocated duplicate effects or voices')
  opened = own.restarts.last.first
  assert(Geometry.calls.last == [5.0, 4.0, 180.0, 3, map, '1'] &&
    opened[:taps].none? { |tap| tap[:material] == :door } && opened[:taps] != config[:taps],
    'Restart retained the old listener position, heading or closed door')
  audio.update(EchoIntegrationTest.snapshot(5, kind: 'land'), viewer: 0, paused: false)
  assert(own.plays == 3 && own.restarts.last.first == config && Geometry.calls.last[3] == 5,
    'Landing did not reconfigure echo')
  calls = Geometry.calls.length
  audio.update(EchoIntegrationTest.snapshot(7, seat: 1), viewer: 0, paused: false)
  enemy = EchoIntegrationTest.voice(audio, 1)
  assert(!enemy.equal?(own) && enemy.effects.empty? && Geometry.calls.length == calls, 'Enemy steps received echo')
  audio.update(EchoIntegrationTest.snapshot(9, kind: 'shot'), viewer: 0, paused: false)
  shot = program.sounds.reverse.find { |asset, _, _| asset == 'deathmatch_shot' }.last
  assert(shot.effects.empty? && Geometry.calls.length == calls, 'Non-step own voice received echo')
  puts 'PASS echo integration: real geometry and effect, configure/reset ordering, current doors, landing, enemy and shot isolation'

  program.preferences['echo_strength'] = 12
  audio.refresh_preferences
  audio.update(EchoIntegrationTest.snapshot(11), viewer: 0, paused: false)
  assert((EchoIntegrationTest.voice(audio).effects.first.configuration[:gain] - 10**0.6).abs < 1e-9,
    'Strength change requires a new game')
  program.preferences['echo'] = false
  audio.refresh_preferences
  audio.update(EchoIntegrationTest.snapshot(13), viewer: 0, paused: false)
  dry = EchoIntegrationTest.voice(audio)
  assert(dry.effects.empty? && own.closed && dry.restarts == [[]], 'Disabling echo kept a DSP on the own-step voice')
  assert(dry.volume == 0.65 * 0.48 && dry.pan.zero? && dry.frequency == 48_000, 'Echo-off mix differs from v7')
  program.preferences['echo'] = true
  audio.refresh_preferences
  audio.update(EchoIntegrationTest.snapshot(15), viewer: 0, paused: false)
  assert(EchoIntegrationTest.voice(audio).effects.length == 1 && dry.closed, 'Re-enabling echo requires a new game')
  audio.update(EchoIntegrationTest.snapshot(17, seat: 0), viewer: 1, paused: false)
  assert(EchoIntegrationTest.voice(audio).effects.empty?, 'Changing viewer with HRTF off retained own echo on an enemy')
  audio.close
  assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'Echo voice lifecycle leaks ownership')
  puts 'PASS echo integration: hot strength/toggle, v7 dry mix, HRTF independence, viewer changes and cleanup'

  [3, 6, 7, 12, 21, 36].each do |tile|
    audio = GameRoomDeathmatch::Audio.new(Program.new)
    audio.map = GameRoomDeathmatch::Maps::Map.new(id: "echo_floor_#{tile}", name: 'Echo floor', width: 20, height: 20,
      tile_runs: [[tile.to_s, 400]], doors: [], ambient: [], entities: [], warnings: [])
    audio.load
    [[2, 'step', 1], [3, 'step', 2], [4, 'land', 2]].each do |number, kind, variant|
      audio.update(EchoIntegrationTest.snapshot(number, kind: kind), viewer: 0, paused: false)
      bank = {6 => 18, 7 => 16, 12 => 10, 36 => 21}.fetch(tile, tile)
      asset = "deathmatch_step_#{bank}_#{variant}"
      sound = audio.instance_variable_get(:@sounds).fetch([0, asset])
      assert(sound.effects.first.configuration[:brightness] == GameRoomDeathmatch::EchoCompensation.for(asset),
        "Wrong resolved profile for #{asset} / #{kind}")
      assert(sound.effects.first.configuration[:front_profile] == asset,
        "Wrong frontal approach profile for #{asset} / #{kind}")
    end
    audio.close
  end
  puts 'PASS echo integration: resolved floor assets and landing variant select matching compensation'

  [false, true].each do |enabled|
    Audio3DEffect.ready = !enabled
    program = Program.new
    program.preferences['echo'] = enabled
    audio = GameRoomDeathmatch::Audio.new(program)
    audio.map = map
    audio.load
    calls = Geometry.calls.length
    audio.update(EchoIntegrationTest.snapshot(1), viewer: 0, paused: false)
    sound = EchoIntegrationTest.voice(audio)
    assert(sound.effects.empty? && sound.restarts == [[]] && Geometry.calls.length == calls,
      'Disabled/unavailable echo changed the v7 path')
    audio.close
  end
  puts 'PASS echo integration: disabled and unavailable engines attach no effect and skip geometry'
  effect_class = GameRoomDeathmatch.send(:remove_const, :EchoEffect)
  begin
    program = Program.new
    audio = GameRoomDeathmatch::Audio.new(program)
    audio.map = map
    audio.load
    audio.update(EchoIntegrationTest.snapshot(1), viewer: 0, paused: false)
    dry = EchoIntegrationTest.voice(audio)
    audio.update(EchoIntegrationTest.snapshot(3), viewer: 0, paused: false)
    assert(EchoIntegrationTest.voice(audio).equal?(dry) && dry.effects.empty? && dry.seeks == 2,
      'Missing host effect support changed v7 dry voice reuse')
    audio.close
  ensure
    GameRoomDeathmatch.const_set(:EchoEffect, effect_class)
  end
  puts 'PASS echo integration: missing host effect support preserves dry voice reuse'
ensure
  audio&.close
end

root = File.expand_path('../../..', __dir__)
[false, true].each do |binary|
  source = <<~RUBY
    class SoundEffect; end
    require_relative './test/support/binary_rules_load' if #{binary}
    require_relative './lib/deathmatch/audio'
    abort 'Production echo missing at native startup' unless defined?(GameRoomDeathmatch::EchoEffect)
    abort 'Missing Steam Audio reported as available' if GameRoomDeathmatch::EchoEffect.available?
    if #{binary}
      path = File.join(BinaryRulesLoad::ROOT, 'lib/deathmatch/echo_effect.rb')
      abort 'Echo bypassed binary loading' unless BinaryRulesLoad.instance_variable_get(:@loaded)[path]
    end
  RUBY
  output, status = Open3.capture2e(RbConfig.ruby, '-e', source, chdir: root)
  assert(status.success?, "Native audio startup failed (binary=#{binary}): #{output}")
end
puts 'PASS echo integration: plain and binary native startup load the production effect without Steam Audio availability'
