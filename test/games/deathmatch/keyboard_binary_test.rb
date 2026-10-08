require_relative '../../support/binary_rules_load'
require_relative '../../../lib/deathmatch/engine'

required = ['Turn left by 1 degree', 'Turn right by 1 degree',
  'J: turn left by 1 degree.', 'L: turn right by 1 degree.',
  'Left arrow: turn left by 1 degree.', 'Right arrow: turn right by 1 degree.',
  'U: turn left by 45 degrees.', 'O: turn right by 45 degrees.',
  'Shift+U: turn left by 90 degrees.', 'Shift+O: turn right by 90 degrees.',
  'K: attack with the selected weapon.', 'Left Ctrl: attack with the selected weapon.', 'Right Ctrl: attack with the selected weapon.', 'Space: jump.']
required.each { |source| raise "Missing Polish keyboard help: #{source}" if RULES_CATALOG[source].to_s.empty? }
compass = {'North.' => "P\u00f3\u0142noc.", 'North-east.' => "P\u00f3\u0142nocny wsch\u00f3d.", 'East.' => "Wsch\u00f3d.",
  'South-east.' => "Po\u0142udniowy wsch\u00f3d.", 'South.' => "Po\u0142udnie.", 'South-west.' => "Po\u0142udniowy zach\u00f3d.",
  'West.' => "Zach\u00f3d.", 'North-west.' => "P\u00f3\u0142nocny zach\u00f3d."}
compass.each { |source, polish| raise "Wrong Polish compass direction for #{source}: #{RULES_CATALOG[source].inspect}" unless RULES_CATALOG[source] == polish }
spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
surface = GameSurfaces::DeathmatchSurface.new(spec)
spoken = []
surface.define_singleton_method(:speak) { |text| spoken << text }
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
surface.present(engine.snapshot, '')
surface.handle_command('health')
raise "Wrong Polish health announcement: #{spoken.last.inspect}" unless spoken.last == '100 zdrowia.'
raise 'Installer does not use eight-second respawn' unless GameRoomDeathmatch::Engine::RESPAWN_TIME == 8.0
puts 'PASS binary runtime: Polish keyboard help, actual number-first health speech and eight-second respawn'
