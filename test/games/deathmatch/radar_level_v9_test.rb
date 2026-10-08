require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/engine'
require_relative '../../support/deathmatch_audio'

def assert(value, message)
  raise message unless value
end

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4.0, 4.0, 70.0
state = engine.snapshot.merge('fx' => [])
[
  [nil, 'deathmatch_radar'],
  [[0, 1], 'deathmatch_locate'],
  [[0, 0], 'deathmatch_radar_friend']
].each do |teams, asset|
  program = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(program, clock: -> { 0.0 })
  audio.teams = teams
  audio.load
  [[0, 1.0], [10, 0.8125], [12, 0.775], [12.9, 0.775], [20, 0.625], [24, 0.55], [24.9, 0.55], [25, 0.53125], [26, 0.5125]].each do |distance, expected|
    state['p'][1][0, 2] = [4.0 + distance, 4.0]
    audio.update(state, viewer: 0, paused: false)
    sound = program.sounds.find { |name, _, _| name == asset }&.last
    assert(sound&.playing? && (sound.volume - expected).abs < 1e-9,
      "#{asset} at #{distance} m: expected #{expected}, got #{sound&.volume.inspect}")
  end
  sound = program.sounds.find { |name, _, _| name == asset }.last
  [40.001, 41].each do |distance|
    state['p'][1][0, 2] = [4.0 + distance, 4.0]
    audio.update(state, viewer: 0, paused: false)
    assert(!sound.playing?, "#{asset} audible at #{distance} m")
    audio.send(:position_sound, sound, asset, 48_000, 4.0 + distance, 4.0, false, 'radar')
    assert(sound.volume.zero?, "#{asset} attenuation is not clamped to zero at #{distance} m")
  end
  state['p'][1][0, 2] = [16.0, 4.0]
  program.gain = 0.5
  audio.update(state, viewer: 0, paused: false)
  sound = program.sounds.reverse.find { |name, _, voice| name == asset && !voice.closed }.last
  assert(sound.playing? && (sound.volume - 0.3875).abs < 1e-9, "#{asset} ignores game volume")
  audio.close
  puts "PASS #{asset}: audible near and far levels, silence beyond 40 m and game volume"
end

level = GameRoomDeathmatch::Audio.method(:radar_level)
(0..40_000).each do |millimetres|
  distance = millimetres / 1000.0
  assert(level.call(distance) == 1.0 - 0.75 * distance.floor / 40.0, "Wrong curve at #{distance}")
  assert(level.call(distance) > 0, "Silent target at #{distance}")
end
levels = (0..40).map { |metres| level.call(metres) }
assert(levels.each_cons(2).all? { |a, b| a > b }, 'Radar curve does not decrease monotonically by metre')
assert(level.call(40) == 0.25, 'Far boundary is not 25 percent amplitude')
puts 'PASS pure radar level: approved metre-rounded 40 m curve, monotonic and never silent in range'
