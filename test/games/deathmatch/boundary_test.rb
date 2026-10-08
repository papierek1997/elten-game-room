require_relative '../../../lib/deathmatch/engine'

def assert(value, message)
  raise message unless value
end

[[0.36, 4.0, 270.0], [31.64, 4.0, 90.0], [4.0, 0.36, 180.0], [4.0, 23.64, 0.0]].each do |x, y, angle|
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  player = engine.players.first
  player.x, player.y, player.angle = x, y, angle
  engine.step(0.1, inputs: {0 => {forward: 1}})
  effects = engine.snapshot['fx'].select { |fx| fx[1] == 'boundary' }
  assert(effects.length == 1, "reaching map edge at #{angle} degrees produced no distinct boundary cue")
  engine.step(0.1, inputs: {0 => {forward: 1}})
  assert(engine.snapshot['fx'].count { |fx| fx[1] == 'boundary' } == 1, 'held edge movement flooded audio')
  engine.step(0.4, inputs: {0 => {forward: 1}})
  assert(engine.snapshot['fx'].count { |fx| fx[1] == 'boundary' } == 2, 'edge cue stopped while movement remained blocked')
  assert(engine.walkable?(player.x, player.y), 'boundary audio allowed movement outside the map')
end
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
player = engine.players.first
player.x, player.y, player.angle = 8.6, 8.0, 90.0
engine.step(0.1, inputs: {0 => {forward: 1}})
assert(engine.snapshot['fx'].any? { |fx| fx[1] == 'bump' }, 'interior collision lost its bump cue')
assert(engine.snapshot['fx'].none? { |fx| fx[1] == 'boundary' }, 'interior obstacle was announced as the map edge')
puts 'PASS four audible map edges, bounded repetition and distinct interior collisions'
