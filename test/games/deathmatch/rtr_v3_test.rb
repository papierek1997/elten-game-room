require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/mouse_input'
require_relative '../../support/deathmatch_audio'
require_relative '../../support/deathmatch_mouse'

def assert(value, message)
  raise message unless value
end

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
player = engine.players[0]
player.x, player.y, player.angle = 4.0, 4.0, 60.0
engine.players[1].x, engine.players[1].y = 20.0, 20.0
engine.step(0.5, inputs: {0 => {forward: 1}})
sliding = Math.hypot(player.x - 4.0, player.y - 4.0)
assert((sliding - 3.0).abs < 0.05, "Free diagonal movement changed speed: #{sliding}")
player.x, player.y, player.angle = 4.0, 23.64, 30.0
start_x = player.x
engine.step(0.5, inputs: {0 => {forward: 1}})
assert(player.x - start_x > 2.9, "Walking into a wall at an angle slowed the slide: #{player.x - start_x}")
player.x, player.y, player.angle = 4.0, 23.0, 0.0
start_x = player.x
engine.step(0.5, inputs: {0 => {forward: 1}})
assert((player.x - start_x).abs < 0.001, 'Walking straight into a wall slid sideways')
puts 'PASS walls: angled contact slides at full speed, head-on contact stops'

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.players[1].x, engine.players[1].y = 30.0, 22.0
engine.players[0].shield_left = 0
engine.inventories[0].pickup(3)
engine.command(0, 'weapon_select_3')
engine.inventories[0].clips = 100
shots = []
now = 0.0
last = engine.players[0].ammo
while now < 0.721
  engine.step(0.02, inputs: {0 => {fire: true}})
  now += 0.02
  shots << now if engine.players[0].ammo < last
  last = engine.players[0].ammo
end
gaps = shots.each_cons(2).map { |a, b| b - a }
average = gaps.sum / gaps.length
assert((average - 0.048).abs < 0.002, "Held MG-4 lost fractional cooldown time: average #{average}")
puts "PASS automatic fire keeps its cadence at 50 fps: MG-4 average #{(average * 1000).round(1)} ms"

program = RadarProgramProbe.new
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4.0, 4.0, 0.0
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
volumes = [10, 30, 35.5, 37].map do |distance|
  state = engine.snapshot.merge('fx' => [[distance.to_i + 1, 'reload_3', 1, 4.0, 4.0 + distance, nil]])
  state['p'][1][0, 2] = [4.0, 4.0 + distance]
  audio.update(state, viewer: 0, paused: false)
  program.sounds.reverse.find { |asset, _, _| asset == 'rtr_weapon_3_reload' }.last.volume
end
expected = 0.9 / (1.0 + 10 * 0.12)
assert((volumes[0] - expected).abs < 0.000001, "Enemy reload is not 10% quieter: #{volumes[0]}")
assert(volumes[1] > volumes[2] && volumes[2] > 0, 'Enemy reload stopped fading before its range')
assert(volumes[3].zero?, 'Enemy reload is audible beyond 36 map units')
state = engine.snapshot.merge('fx' => [[50, 'shot_3', 1, 4.0, 14.0, nil]])
state['p'][1][0, 2] = [4.0, 14.0]
audio.update(state, viewer: 0, paused: false)
shot = program.sounds.reverse.find { |asset, _, _| asset == 'rtr_weapon_3_fire' }.last
assert((shot.volume - 1.0 / (1.0 + 10 * 0.12)).abs < 0.000001, 'Enemy gunshots were quietened with reloads')
puts 'PASS enemy reload: 10% quieter and silent from 36 units; gunshots unchanged'

state = engine.snapshot
state['p'][1][0, 2] = [8.0, 4.0]
audio.update(state, viewer: 0, paused: false)
assert(audio.locate(1), 'V locate sound did not play')
locate = program.sounds.find { |asset, _, _| asset == 'deathmatch_locate' }.last
assert(locate.pan > 0.9 && locate.volume > 0, 'V locate sound is not on the right')
right_frequency = locate.frequency
state['p'][1][0, 2] = [4.0, 0.0]
audio.update(state, viewer: 0, paused: false)
audio.locate(1)
assert(locate.frequency < right_frequency, 'V locate sound is not lower behind the listener')
far = locate.volume
state['p'][1][0, 2] = [4.0, 1.0]
audio.update(state, viewer: 0, paused: false)
audio.locate(1)
assert(locate.volume > far, 'V locate sound does not become louder when closer')
assert(GameRoomDeathmatch::Audio::ASSETS.include?('deathmatch_locate'), 'Locate sound is not declared')
audio.close
puts 'PASS V locate: left/right pan, distance fade and lower pitch behind'

host = deathmatch_mouse_host
api = DeathmatchMouseAPI.new
device = GameRoomDeathmatch::WindowsMouse.new(api: api, window: host)
mouse = GameRoomDeathmatch::MouseInput.new(device: device)
mouse.sample(active: true)
host.window_proc(42, 0x204, 0x0002, 0)
host.window_proc(42, 0x20A, (120 << 16), 0)
host.window_proc(42, 0x20A, ((0x10000 - 120) << 16), 0)
host.window_proc(42, 0x20A, ((0x10000 - 120) << 16) | 0x0008, 0)
input = mouse.sample(active: true)
assert(input[:commands] == %w[reload weapon_previous weapon_next], "Mouse commands wrong: #{input[:commands].inspect}")
assert(!input[:fire], 'Right mouse button fired')
assert(mouse.sample(active: true)[:commands].empty?, 'Mouse commands were replayed')
mouse.clear
puts 'PASS mouse: right button reloads, wheel up previous, wheel down next, Ctrl+wheel ignored'
