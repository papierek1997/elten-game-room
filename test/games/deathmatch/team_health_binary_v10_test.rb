require_relative '../../support/binary_rules_load'
require_relative '../../support/deathmatch_rules'
require_relative '../../../lib/deathmatch/engine'

paths = %w[games/deathmatch.rb lib/game_surfaces/deathmatch_surface.rb lib/deathmatch/preferences.rb]
paths.each do |path|
  raise "Not loaded as binary: #{path}" unless BinaryRulesLoad.instance_variable_get(:@loaded)[File.join(BinaryRulesLoad::ROOT, path)]
end
game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: DeathmatchRulesTest::Transport.new)
%w[en fallback].each do |language|
  GameRoomTestLocalization.use_language(language)
  session = DeathmatchRulesTest.session(players: %w[Alice Bob Carol Dave Eve Frank], options: {'mode' => 'team'})
  replay = game.replay(session, [], repository)
  spec = game.surface_spec(replay, 'Alice')
  spec.players[2], spec.players[4] = 'Żaneta'.b, 'Łukasz'.b
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  engine = GameRoomDeathmatch::Engine.new(player_count: 6)
  engine.players[2].health = 81
  engine.players[4].health, engine.players[4].respawn_left = 0, 2.0
  surface.present(engine.snapshot, '')
  $spoken_messages.clear
  shortcut = game.custom_game_shortcuts(replay, 'Alice').find { |item| item.key == 'h' && item.modifiers == [:shift] }
  surface.handle_command(shortcut.action_name, shortcut.payload || {})
  raise "Binary health readout differs: #{$spoken_messages.inspect}" unless $spoken_messages == ['Żaneta 81. Łukasz respawning. You 100.']
  raise 'Binary readout is not valid UTF-8' unless $spoken_messages.first.encoding == Encoding::UTF_8 && $spoken_messages.first.valid_encoding?
  field = surface.fields.first
  form = GameRoomUI::Form.new(surface.fields)
  GameRoomShortcutBindings.bind(form, surface.fields, [shortcut], consume: ->(_key) {}) { raise 'Help executed a shortcut' }
  raise 'Binary dynamic help differs' unless GameRoomContextHelp.field_tips(field).include?('Shift+H, read team health.')
  puts "PASS #{language}: binary runtime, native-name bytes normalized to UTF-8, living/dead team health and shared dynamic help"
end
