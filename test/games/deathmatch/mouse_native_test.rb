require_relative '../../../lib/deathmatch/mouse_input'

def assert(value, message)
  raise message unless value
end

require_relative '../../support/deathmatch_mouse'
host = deathmatch_mouse_host
assert(defined?(GameRoomDeathmatch::WindowsMouse), 'Deathmatch has no guarded Windows mouse device')
api = DeathmatchMouseAPI.new
device = GameRoomDeathmatch::WindowsMouse.new(api: api, window: host)
mouse = GameRoomDeathmatch::MouseInput.new(device: device)
assert(mouse.sample(active: true) == {aim: 0, fire: false}, 'Activation reused old mouse motion')
api.position = [540, 470]
assert(mouse.sample(active: true)[:aim] == 10, 'Windows relative motion was not sampled or reanchored')
assert(api.position == api.center, 'Relative aiming reached a desktop boundary instead of recentering')
assert(host.window_proc(42, 0x201, 1, 0) == 17, 'Mouse bridge replaced the host window procedure')
host.window_proc(42, 0x202, 0, 0)
assert(mouse.sample(active: true)[:fire], 'Native WM_LBUTTONDOWN/UP between frames lost a short click')
assert(!mouse.sample(active: true)[:fire], 'Native released click was replayed')
host.window_proc(42, 0x201, 0x0009, 0)
host.window_proc(42, 0x202, 0, 0)
assert(!mouse.sample(active: true)[:fire], 'Native event-time Ctrl modifier was forgotten')
[0x10, 0x11, 0x12, 0x5B, 0x5C].each do |key|
  host.window_proc(42, 0x100, key, 0)
  host.window_proc(42, 0x201, 1, 0)
  host.window_proc(42, 0x202, 0, 0)
  host.window_proc(42, 0x101, key, 0)
  api.position = [560, 400]
  input = mouse.sample(active: true)
  assert(!input[:fire], 'A fully released native modifier-click escaped event-time guarding')
  assert(input[:aim] == 0, 'Mouse movement under a released modifier became gameplay')
end
api.down = true
host.window_proc(42, 0x201, 1, 0)
assert(mouse.sample(active: true)[:fire], 'Native held left button did not fire')
api.foreground = 99
before = api.warps.length
host.window_proc(42, 0x8, 0, 0)
assert(!mouse.sample(active: true)[:fire] && api.warps.length == before, 'Focus loss moved another application cursor or fired')
api.foreground = 42
mouse.sample(active: true)
assert(!mouse.sample(active: true)[:fire], 'Focus return reused a held left button')
api.down = false
host.window_proc(42, 0x202, 0, 0)
mouse.sample(active: true)
api.down = true
host.window_proc(42, 0x201, 1, 0)
assert(mouse.sample(active: true)[:fire], 'New click after release remained blocked')
api.center = nil
assert(!mouse.sample(active: true)[:fire] && !device.running?, 'Failed cursor sampling left held fire active')
api.center = [500, 400]
mouse.sample(active: true)
mouse.clear
before = api.warps.length
host.window_proc(42, 0x201, 1, 0)
assert(!device.running? && api.warps.length == before, 'Detached mouse bridge retained capture')
3.times { mouse.sample(active: true); mouse.clear }
assert(host.singleton_class.ancestors.count { |entry| entry.instance_methods(false).include?(:window_proc) } == 2,
  'Repeated activation stacked host window hooks')
assert(host.instance_variable_get(:@game_room_deathmatch_mouse).nil?, 'Detached host retained the application mouse object')
puts 'PASS Windows relative mouse, native quick clicks, modifiers, foreground safety, release and bounded host bridge'
