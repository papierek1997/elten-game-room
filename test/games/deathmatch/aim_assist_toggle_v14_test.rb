require_relative 'support/aim_v13'

input = DeathmatchAimV13::Input.new(target: true)
input.surface.apply_preferences('aim_assist' => false)
assert(input.frame(0, [0x4C]) == 5.0, 'Plain turning lost the exact first degree')
input.frame(0.08, [0x4C])
assert((input.total - 5.0).abs < 1e-9, 'Plain turning repeated before 0.08 seconds')
[0.2, 0.3, 0.4, 0.6, 1.0].each do |time|
  input.frame(time, [0x4C])
  elapsed = time - 0.08
  ramp = [elapsed, 0.25].min
  expected = 5 + 90 * ramp + 900 * ramp**2 + 540 * [elapsed - 0.25, 0].max
  assert((input.total - expected).abs < 1e-6, "Plain turning at #{time}s turned #{input.total}, expected #{expected} without a brake")
end
puts 'PASS disabling aim assist preserves the turning curve, without a lock pause'

on = DeathmatchAimV13::Input.new(target: true)
on.surface.apply_preferences('aim_assist' => true)
on.frame(0, [0x4C])
on.frame(0.2, [0x4C])
on.frame(0.3, [0x4C])
assert(on.total.between?(25.98, 26.3), 'Aim assist on no longer pauses on the target')
puts 'PASS with aim assist the keyboard still pauses on the target'

preferences = GameRoomDeathmatch::Preferences
assert(preferences.normalize({})['aim_assist'] == true && preferences.normalize('aim_assist' => false)['aim_assist'] == false,
  'Aim assist setting is not stored or not on by default')

class AssistProgram < RadarProgramProbe
  attr_accessor :prefs
  private
  def deathmatch_preferences = @prefs
end
lock_count = ->(assist) do
  program = AssistProgram.new
  program.prefs = {'aim_assist' => assist}
  audio = GameRoomDeathmatch::Audio.new(program, clock: -> { 0.0 })
  audio.load
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4.0, 4.0, 0.0
  engine.players[1].x, engine.players[1].y = 4.0, 10.0
  engine.players.each { |player| player.shield_left = 0.0 }
  audio.update(engine.snapshot, viewer: 0, paused: false)
  result = program.sounds.count { |id, _, sound| id == GameRoomDeathmatch::AimAssist::SOUNDS[:target_lock] && sound.plays > 0 }
  radar = program.sounds.count { |id, _, sound| id == 'deathmatch_radar' && sound.plays > 0 }
  audio.close
  [result, radar]
end
assert(lock_count.(true) == [1, 0], "Aim assist on lost the lock signal: #{lock_count.(true)}")
assert(lock_count.(false) == [0, 1], "Aim assist off still plays the lock signal instead of the radar: #{lock_count.(false)}")
puts 'PASS aim assist off: no lock signal, the ordinary radar ping plays instead'
