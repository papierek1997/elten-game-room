require_relative 'background_help_native'
require_relative 'deathmatch_client'
require_relative '../../lib/deathmatch/engine'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../lib/game_surfaces/deathmatch_surface'

class DeathmatchTurnSpeedCase
  attr_accessor :now, :allowed_commands
  attr_reader :surface, :field, :form, :driver, :engine, :total, :start, :seen_commands

  def initialize(heading: 0, viewer: 0)
    @now, @total, @allowed_commands, @seen_commands = 10_000.125, 0, [], []
    @viewer, @initial_heading = viewer, heading
    @driver = DeathmatchClientTest::KeyboardDriver.new(self)
    $native_tutorial_driver = @driver
    EltenAPI::KeyboardState.reset
    spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
      viewer: viewer, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
    @surface = GameSurfaces::DeathmatchSurface.new(spec)
    @field = @surface.fields.first
    @field.instance_variable_set(:@clock, -> { @now })
    @form = GameRoomUI::Form.new([@field, EditBox.new('Chat', text: 'Keep this text', quiet: true)], quiet: true)
    @form.game_room_background_help_enabled = true
    @form.focus
    @engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    @engine.players[viewer].angle = heading
    @surface.present(@engine.snapshot, '')
    @start = @now
  end

  def frame(elapsed, events = [], held: [], consume: true)
    @now = @start + elapsed - 0.02
    @driver.frame(@form, events, held: held)
    consume ? take_input : nil
  end

  def take_input
    input = @surface.input(@form)
    @total += input[:aim]
    @engine.aim(@viewer, input[:aim])
    expected = (@initial_heading + @total) % 360
    assert((@engine.players[@viewer].angle - expected).abs < 0.000001, 'Keyboard aim did not reach the real Engine unchanged')
    assert(input[:turn] == 0 && (input[:commands] - @allowed_commands).empty?, 'Keyboard aim escaped into continuous turn or reliable commands')
    @seen_commands.concat(input[:commands])
    input
  end

  def press(key, modifiers = [])
    keys = modifiers + [key]
    modifiers.map { |code| [code, true, @driver.state([code])] } + [[key, true, @driver.state(keys)]]
  end

  def tap(key, modifiers = [])
    press(key, modifiers) + [[key, false]] + modifiers.reverse.map { |code| [code, false] }
  end
end
