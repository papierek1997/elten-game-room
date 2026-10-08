require_relative '../../../support/background_help_native'
require_relative '../../../support/deathmatch_client'
require_relative '../../../support/deathmatch_audio'
require_relative '../../../../lib/deathmatch/audio'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../../lib/game_surfaces/deathmatch_surface'
GameRoomTestLocalization.use_language('en') if defined?(BinaryRulesLoad)

module DeathmatchAimV13
  def self.map(door: false)
    cells = Array.new(40 * 40, '1')
    cells[4 * 40 + 8] = '-1' if door
    GameRoomDeathmatch::Maps::Map.new(id: 'aim_v13', name: 'Aim', width: 40, height: 40,
      tile_runs: cells.chunk(&:itself).map { |tile, run| [tile, run.length] },
      ambient: [], entities: [], doors: [], warnings: [])
  end

  class Input
    attr_reader :surface, :field, :form, :clock, :engine, :total
    def initialize(target: false, angle: 30.0, teams: nil)
      @clock = Struct.new(:now).new(0.0)
      @driver = DeathmatchClientTest::KeyboardDriver.new(@clock)
      $native_tutorial_driver = @driver
      EltenAPI::KeyboardState.reset
      spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
        viewer: 0, scores: [0, 0], deaths: [0, 0], teams: teams, finished: false, can_join: false)
      @surface = GameSurfaces::DeathmatchSurface.new(spec)
      @field = @surface.fields.first
      @field.instance_variable_set(:@clock, -> { @clock.now })
      @form = GameRoomUI::Form.new(@surface.fields, quiet: true)
      @form.focus
      @engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: DeathmatchAimV13.map)
      @surface.aim_map = @engine.map if @surface.respond_to?(:aim_map=)
      @engine.players[0].x, @engine.players[0].y, @engine.players[0].angle = 4.0, 4.0, 0.0
      radians = angle * Math::PI / 180.0
      @engine.players[1].x, @engine.players[1].y = 4 + 10 * Math.sin(radians), 4 + 10 * Math.cos(radians)
      @surface.present(@engine.snapshot, '') if target
      @total, @held = 0.0, []
      frame(0.0)
    end

    def frame(time, keys = [], mouse: nil)
      @clock.now = time - 0.02
      events = (@held - keys).map { |key| [key, false] } + (keys - @held).map { |key| [key, true, @driver.state(keys)] }
      @driver.frame(@form, events, held: keys)
      @held = keys.dup
      if mouse
        value = mouse
        @surface.instance_variable_get(:@mouse).define_singleton_method(:sample) do |active:|
          {aim: active ? value : 0, fire: false, commands: []}
        end
      end
      input = @surface.input(@form)
      @total += input[:aim]
      @engine.aim(0, input[:aim])
      input[:aim]
    end
  end
end
