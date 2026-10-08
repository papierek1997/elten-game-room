require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_mouse'
require_relative '../../../lib/deathmatch/engine'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'

h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = driver
  EltenAPI::KeyboardState.reset
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 1, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  tips = surface.fields.first.get_tips
  assert(surface.fields.first.is_a?(EltenAPI::Controls.const_get(:Button)), 'Mouse test did not use the native host field')
  assert(tips.include?(GameRoomLocalization.translate('Mouse left or right: turn.')) &&
    tips.include?(GameRoomLocalization.translate('Left mouse button: attack with the selected weapon.')),
    'Native help does not expose the mouse controls')
  api, host = DeathmatchMouseAPI.new, deathmatch_mouse_host
  device = GameRoomDeathmatch::WindowsMouse.new(api: api, window: host)
  surface.instance_variable_set(:@mouse, GameRoomDeathmatch::MouseInput.new(device: device))
  chat = EditBox.new('Chat', text: 'Draft', quiet: true)
  form = GameRoomUI::Form.new(surface.fields + [chat], quiet: true)
  form.game_room_background_help_enabled = true
  form.focus
  bob = h.clients['Bob']
  bob.attach_view(form, surface)
  step = ->(events = [], held = []) do
    driver.frame(form, events, held: held)
    h.native_bus.finish
    h.clients['Alice'].frame
  end
  5.times { step.call }
  engine = h.clients['Alice'].engine
  engine.players[0].x, engine.players[0].y = 5, 2
  engine.players[1].x, engine.players[1].y = 2, 2
  bob.instance_variable_set(:@next_send, h.now + 0.04)
  api.position = [860, 400]
  host.window_proc(42, 0x201, 1, 0)
  host.window_proc(42, 0x202, 0, 0)
  step.call
  6.times { step.call }
  assert(engine.players[1].angle == 90 && engine.players[1].ammo == 49 && engine.players[0].health == 93,
    'Native guest mouse tap/aim did not reach real host Engine through reliable EventChannel')
  20.times { step.call }
  engine.players[1].ammo = 49
  host.window_proc(42, 0x201, 1, 0)
  host.window_proc(42, 0x202, 0, 0)
  step.call([[0x52, true, driver.state([0x52])], [0x52, false]])
  5.times { step.call }
  assert(engine.players[1].reload_left > 0 && engine.players[1].ammo == 49, 'Mouse click overtook same-frame native R reload')
  before = api.warps.length
  bob.instance_variable_set(:@network_wait, true)
  4.times { step.call }
  assert(api.warps.length <= before + 1 && !device.running?, 'Network wait recaptured and warped the mouse each frame')
  bob.instance_variable_set(:@network_wait, false)
  api.down = true
  5.times { step.call }
  seq = bob.instance_variable_get(:@event_sequence)
  20.times { step.call }
  assert(bob.instance_variable_get(:@event_sequence) == seq, 'Held mouse fired after network wait')
  api.down = false
  host.window_proc(42, 0x202, 0, 0)
  step.call
  step.call([[0x09, true], [0x09, false]])
  assert(form.fields[form.index].equal?(chat) && !device.running?, 'Native Tab retained mouse capture over chat')
  before = api.warps.length
  api.down = true
  5.times { step.call }
  assert(api.warps.length == before && chat.text == 'Draft', 'Mouse input changed cursor or chat outside playfield')
  step.call([[0x10, true], [0x09, true]], [0x10, 0x09])
  5.times { step.call }
  assert(bob.instance_variable_get(:@event_sequence) == seq, 'Chat-held left button fired on return')
  api.down = false
  host.window_proc(42, 0x202, 0, 0)
  step.call
  form.show_game_room_help
  3.times { step.call }
  assert(!device.running?, 'Native F1 reader retained mouse capture')
  assert(chat.text == 'Draft', 'Native help changed chat draft')
  puts 'PASS native Form/KeyboardState + Windows mouse messages -> guest Client -> real EventChannel -> real Engine; aim, quick click, reload order, wait, chat and help'
ensure
  h.close
end
assert(!device.running? && host.instance_variable_get(:@game_room_deathmatch_mouse).nil?, 'Client close retained mouse capture or application hook')
