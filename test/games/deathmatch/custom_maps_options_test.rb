require 'tmpdir'
require_relative '../../support/deathmatch/custom_maps'
require_relative '../../../lib/deathmatch/map_editor/storage'
require_relative '../../../games/deathmatch'
include GameRoomTest::Assertions

game = GameRoomGames::Deathmatch.new
original_choices = game.option_definitions.find { |item| item.key == 'map' }.choices.map(&:to_h)
Dir.mktmpdir('custom-map-options-', ENV['TMPDIR']) do |root|
  program = Struct.new(:data_path).new(root)
  storage = GameRoomDeathmatch::MapEditor::Storage.new(program)
  document = CustomMapFixture.document
  path = storage.save(document)
  entry = GameRoomDeathmatch::CustomMaps.build(document.serialize)
  editor = game.option_editor_game(program: program, creating_table: true)
  choices = editor.option_definitions.find { |item| item.key == 'map' }.choices
  assert(choices.any? { |choice| choice.value == entry.id && choice.label.include?('(my map)') }, 'local map not offered')
  local_label = choices.find { |choice| choice.value == entry.id }.label
  assert(local_label == 'Custom arena (my map), recommended for 2 players', "wrong local label: #{local_label}")
  options = editor.normalize_options('map' => entry.id)
  assert(options[GameRoomSessionContent::OPTION_KEY] == entry.payload, 'selection did not carry map data')
  assert(editor.validation_error(options).nil?, 'valid map was rejected')
  assert(!game.supports_saved_games?, 'realtime save/restore was enabled')
  assert(game.option_definitions.find { |item| item.key == 'map' }.choices.map(&:to_h) == original_choices, 'global choices changed')
  assert(game.options_from_json(JSON.generate(options)) == options, 'remote normalization lost the payload')
  remote_label = game.effective_option_definitions(options).find { |item| item.key == 'map' }.choices.find { |choice| choice.value == entry.id }.label
  assert(remote_label == 'Custom arena (custom map), recommended for 2 players', "wrong received label: #{remote_label}")
  File.unlink(path)
  selected = game.option_editor_game(program: program, initial_options: options)
  restored = selected.normalize_options('map' => entry.id)
  assert(selected.validation_error(restored).nil? && restored == options, 'existing table depends on creator file')
  assert(selected.option_definitions.find { |item| item.key == 'map' }.choices.any? { |choice| choice.value == entry.id }, 'current custom map disappeared')
  selected_label = selected.option_definitions.find { |item| item.key == 'map' }.choices.find { |choice| choice.value == entry.id }.label
  assert(selected_label == remote_label, 'existing table claims a received map belongs to the user')
  canonical = GameRoomDeathmatch::CustomMaps.inflate(entry.payload)
  alternate = Base64.strict_encode64(Zlib::Deflate.deflate(canonical, Zlib::BEST_SPEED))
  assert(alternate != entry.payload, 'fixture did not change compressed bytes')
  remote_options = options.merge(GameRoomSessionContent::OPTION_KEY => alternate)
  remote_editor = game.option_editor_game(program: program, initial_options: remote_options)
  remote_result = remote_editor.normalize_options('map' => entry.id)
  assert(remote_result == remote_options, 'editing existing options recompressed immutable table content')
  assert(remote_editor.validation_error(remote_result).nil?, 'alternative valid compression was rejected')
  broken = options.merge(GameRoomSessionContent::OPTION_KEY => '!')
  assert(game.options_from_json(JSON.generate(broken))['map'] == entry.id, 'corruption silently selected the arena')
  assert(game.validation_error(broken).is_a?(String), 'corruption has no normal validation message')
  assert(game.client_start_error({'options' => JSON.generate(broken)}).is_a?(String), 'corruption can start a realtime client')
  switched = selected.normalize_options('map' => 'rtr_arena')
  assert(!switched.key?(GameRoomSessionContent::OPTION_KEY), 'original selection kept a custom payload')
end
wide = GameRoomDeathmatch::CustomMaps.build(CustomMapFixture.document(width: 60, height: 40).serialize)
assert(wide.minimum < wide.maximum, 'wide fixture has no recommendation interval')
wide_options = {'map' => wide.id, GameRoomSessionContent::OPTION_KEY => wide.payload}
wide_label = game.effective_option_definitions(wide_options).find { |item| item.key == 'map' }.
  choices.find { |choice| choice.value == wide.id }.label
assert(wide_label == "Custom arena (custom map), recommended for #{wide.minimum} to #{wide.maximum} players", 'recommendation interval was lost')
puts 'PASS custom options: scoped local choices, embedded content, missing file, invalid map, original selection'
