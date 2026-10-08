class SoundEffect; end
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../support/deathmatch_audio'

module StepRemapTest
  EXPECTED = {1 => 20, 6 => 18, 7 => 16, 8 => 16, 9 => 21, 11 => 10, 12 => 10, 15 => 22, 17 => 14, 36 => 21}.freeze
  KEPT = [2, 3, 4, 5, 10, 13, 14, 16, 18, 19, 20, 21, 22].freeze
  Surface = Struct.new(:tile) do
    def surface_at(*) = tile
  end

  def self.assert(value, message)
    raise message unless value
  end

  class Sound < RadarSoundProbe
    attr_reader :effects
    attr_accessor :effect_buffer
    def initialize
      super
      @effects = []
    end
    def length = 0.5
    def effect_add(effect) = @effects << effect
    def stop = @effects.each(&:reset)
    def close
      @effects.each(&:close)
      super
    end
  end

  class Program < RadarProgramProbe
    def create_sound_from_asset(asset, loop:)
      sound = Sound.new
      @sounds << [asset, loop, sound]
      sound
    end
    private
    def deathmatch_preferences = {'echo' => true, 'echo_strength' => 6}
  end

  def self.resolve(audio, surface, number, kind)
    audio.map = surface.nil? ? nil : Surface.new(surface)
    audio.send(:step_asset, kind, number, 4.0, 4.0)
  end

  def self.run
    audio = GameRoomDeathmatch::Audio.new(Program.new)
    cases = EXPECTED.merge(KEPT.to_h { |bank| [bank, bank] })
    cases.merge!([nil, -1, 0, 23, 26, 35, 37, 999].to_h { |surface| [surface, 20] })
    table = GameRoomDeathmatch::Audio::SURFACE_REMAP
    assert((table.values - [10, 14, 16, 18, 20, 21, 22]).empty?, 'Rejected or glass replacement target')
    assert((table.keys & table.values).empty?, 'Remapping must not depend on chained lookups')
    assert(table.select { |_source, target| target == 20 }.keys == [1], 'Only fallback may use bank 20')
    assert(table[15] == 22, 'Bank 15 must use bank 22')
    assert(table.values.tally.values.max <= 2, 'A target has more than two remapped source surfaces')
    assert(table.values_at(6, 7, 36).uniq.length == 3, 'Clocktower floors lost their three different targets')
    cases.each do |surface, bank|
      [[2, 'step', 1], [3, 'step', 2], [4, 'land', 2], [5, 'land', 2]].each do |number, kind, variant|
        expected = "deathmatch_step_#{bank}_#{variant}"
        assert(resolve(audio, surface, number, kind) == expected, "Wrong remap for #{surface.inspect}/#{kind}/#{number}: expected #{expected}")
      end
    end
    assert(GameRoomDeathmatch::Audio::SURFACE_REMAP == EXPECTED, 'Unexpected remap table')
    table = GameRoomDeathmatch::Audio.send(:remove_const, :SURFACE_REMAP)
    begin
      GameRoomDeathmatch::Audio.const_set(:SURFACE_REMAP, {}.freeze)
      EXPECTED.each_key do |surface|
        expected = surface == 1 ? 'deathmatch_step1' : "deathmatch_step_#{surface}_1"
        assert(resolve(audio, surface, 2, 'step') == expected, "Deleting the remap must restore bank #{surface}")
      end
      assert(resolve(audio, -1, 3, 'land') == 'deathmatch_step2', 'Deleting fallback remap must restore legacy door audio')
    ensure
      GameRoomDeathmatch::Audio.send(:remove_const, :SURFACE_REMAP)
      GameRoomDeathmatch::Audio.const_set(:SURFACE_REMAP, table)
    end
    audio.close
    puts 'PASS all rejected, kept, unknown, no-map and door surfaces; both feet, landing and reversible table'

    engine = Class.new do
      def self.engine(*) = true
    end
    Object.const_set(:Audio3DEffect, engine)
    EXPECTED.merge(KEPT.to_h { |bank| [bank, bank] }).each do |surface, bank|
      program = Program.new
      audio = GameRoomDeathmatch::Audio.new(program)
      if surface
        audio.map = GameRoomDeathmatch::Maps::Map.new(id: 'step_remap', name: 'Step remap', width: 200, height: 200,
          tile_runs: [[surface.to_s, 40_000]], doors: [], ambient: [], entities: [], warnings: [])
      end
      audio.load
      snapshot = nil
      [[2, 'step', 1], [3, 'step', 2], [4, 'land', 2]].each do |number, kind, variant|
        asset = "deathmatch_step_#{bank}_#{variant}"
        snapshot = {'p' => [[100.0, 197.0, 0.0, 100, 12, 0, 0, 0, 0, 0], [101.0, 197.0, 0.0, 100, 12, 0, 0, 0, 0, 0]],
          'fx' => [[number, kind, 0, 100.0, 197.0, nil]]}
        audio.update(snapshot, viewer: 0, paused: false)
        own = audio.instance_variable_get(:@sounds).fetch([0, asset])
        config = own.effects.fetch(0).instance_variable_get(:@current)
        assert(own.effects.size == 1 && own.plays > 0, 'Missing or duplicated own echo')
        assert(config[:front_profile] == asset && config[:brightness] == GameRoomDeathmatch::EchoCompensation.for(asset),
          "Remapped asset did not select its own echo profiles: #{surface} -> #{asset}")
        if surface
          expected = GameRoomDeathmatch::EchoFront.apply(config[:taps], asset, config[:gain])
          actual = GameRoomDeathmatch::EchoFront.apply(config[:taps], config[:front_profile], config[:gain])
          assert(actual == expected && actual.size == 1, "Frontal balance did not follow #{asset}")
        end
        volume = kind == 'land' ? 0.65 : 0.65 * 0.48
        assert((own.volume - volume).abs < 1e-9 && own.pan.zero?, 'Remap changed own stream mix')
      end
      snapshot['fx'] = [[5, 'step', 1, 101.0, 197.0, nil], [6, 'land', 1, 101.0, 197.0, nil]]
      audio.update(snapshot, viewer: 0, paused: false)
      enemy = audio.instance_variable_get(:@sounds).fetch([1, "deathmatch_step_#{bank}_2"])
      assert(enemy.effects.empty? && enemy.plays == 2, 'Enemy step/landing remap did not stay dry')
      audio.close
      assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'Voice lifecycle leak')
    end
    puts 'PASS real Audio step/land routing: replacement compensation/front balance, unchanged mix, dry enemy and cleanup'
  ensure
    audio&.close
  end
end

StepRemapTest.run
