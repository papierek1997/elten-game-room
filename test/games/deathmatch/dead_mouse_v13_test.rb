require_relative '../../support/deathmatch_keyboard'
require_relative '../../support/deathmatch_mouse'

class LifeMouseDevice < GameRoomDeathmatch::WindowsMouse
  attr_reader :stop_calls
  def stop
    @stop_calls = @stop_calls.to_i + 1
    super
  end
end

helper = DeathmatchTurnSpeedCase.new
surface, form = helper.surface, helper.form
host = deathmatch_mouse_host
api = DeathmatchMouseAPI.new
device = LifeMouseDevice.new(api: api, window: host)
mouse = GameRoomDeathmatch::MouseInput.new(device: device)
surface.instance_variable_set(:@mouse, mouse)
helper.driver.frame(form)
surface.input(form)
assert(device.running? && api.position == api.center, 'Living playfield did not anchor the mouse')
warps = api.warps.length
stops = device.stop_calls
helper.engine.players[0].health = 0
surface.present(helper.engine.snapshot, '')
helper.driver.frame(form)
input = surface.input(form)
assert(device.running? && api.warps.length >= warps && api.position == api.center,
  'Death released the mouse anchor back to the previous desktop cursor position')
assert(device.stop_calls == stops, 'Death invoked the mouse backend release')
api.down = true
host.window_proc(42, 0x201, 1, 0)
host.window_proc(42, 0x204, 0, 0)
host.window_proc(42, 0x20A, 120 << 16, 0)
api.position = [540, 400]
helper.driver.frame(form)
input = surface.input(form)
assert(!input[:fire] && input[:aim] == 0 && input[:commands].empty?, 'Dead mouse input escaped')
assert(device.running? && api.position == api.center, 'Dead click released mouse ownership')
assert(device.stop_calls == stops, 'Dead click invoked the mouse backend release')
helper.engine.players[0].health = 100
surface.present(helper.engine.snapshot, '')
helper.driver.frame(form)
assert(!surface.input(form)[:fire], 'Dead-held click fired after respawn')
api.down = false
host.window_proc(42, 0x202, 0, 0)
helper.driver.frame(form)
surface.input(form)
api.down = true
host.window_proc(42, 0x201, 1, 0)
helper.driver.frame(form)
assert(surface.input(form)[:fire], 'New click after respawn did not fire')
helper.engine.players[0].health = 0
surface.present(helper.engine.snapshot, '')
api.foreground = 99
warps = api.warps.length
host.window_proc(42, 0x8, 0, 0)
helper.driver.frame(form)
surface.input(form)
assert(!device.running? && api.warps.length == warps, 'Real foreground loss retained capture or warped another window')
surface.clear_input
puts 'PASS dead mouse ownership, neutral buttons/wheel/motion, respawn release edge and real foreground loss'

h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob], viewers: %w[Alice Bob], native: true,
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  client = h.clients['Alice']
  surface = helper.surface
  api.foreground, api.down = 42, false
  client.attach_view(form, surface)
  frame = ->(count = 1) do
    count.times do
      helper.driver.frame(form)
      h.advance
    end
  end
  frame.call(40)
  assert(device.running?, 'Client did not own the live mouse')
  engine = client.engine
  engine.players[0].health, engine.players[0].respawn_left = 0, 3
  frame.call(2)
  assert(device.running? && api.position == api.center, 'Client released the dead mouse')
  api.down = true
  host.window_proc(42, 0x201, 1, 0)
  frame.call(2)
  assert(!client.instance_variable_get(:@input_enabled), 'Client enabled dead combat')
  engine.players[0].respawn_left = 0
  frame.call(5)
  ammo = engine.players[0].ammo
  frame.call(8)
  assert(engine.players[0].ammo == ammo, 'Client replayed dead-held fire after respawn')
  h.replay.state[:round] = 1
  h.replay.state[:round_phase] = :intermission
  h.replay.state[:lives] = [3, 3]
  h.replay.state[:deaths] = [0, 0]
  h.refresh
  frame.call(3)
  assert(client.paused && device.running?, 'LMS intermission released mouse ownership')
  api.down = false
  host.window_proc(42, 0x202, 0, 0)
  host.window_proc(42, 0x204, 0, 0)
  host.window_proc(42, 0x20A, 120 << 16, 0)
  frame.call(2)
  assert(engine.players[0].ammo == ammo, 'Intermission mouse buttons reached combat')
  [:settings_open, :network_wait].each do |flag|
    client.instance_variable_set("@#{flag}", true)
    frame.call
    assert(!device.running?, "#{flag} retained mouse ownership")
    client.instance_variable_set("@#{flag}", false)
    frame.call(2)
    assert(device.running?, "#{flag} return failed to restore intermission ownership")
  end
  h.now += 0.04
  client.progress_frame(background: true)
  assert(!device.running?, 'Covered native UI retained mouse ownership')
  frame.call(2)
  assert(device.running?, 'Return from covered native UI did not restore ownership')
  form.index = 1
  form.focus
  frame.call
  assert(!device.running?, 'Dead/intermission chat retained mouse ownership')
  client.detach_view
  assert(!device.running?, 'Leaving table retained mouse ownership')
ensure
  h.close
end
puts 'PASS real Client idle path: death, respawn, LMS intermission, settings/menu/background/network UI, chat and detach'
