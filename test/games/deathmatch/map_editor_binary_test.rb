ENV['ELTEN_TEST_NATIVE_UI'] = '1'
require 'tmpdir'
require_relative '../../support/binary_rules_load'
require_relative '../../support/deathmatch_settings'

editor = GameRoomDeathmatch::MapEditor
app = EltenGameRoom.allocate
old_actions = %i[show_create_table show_join_table show_saved_games show_tournaments show_question_creator
  show_leaderboards show_statistics show_deathmatch_map_editor show_settings show_rules_library show_readme show_changelog]
old_actions.each { |action| app.define_singleton_method(action) { @opened = action } }
old_actions.each_with_index do |action, index|
  app.send(:open_main_option, index)
  assert(app.instance_variable_get(:@opened) == action, "Old menu action #{action} was redirected")
end
assert(EltenGameRoom::MAIN_OPTIONS[7] == 'Edytor map Deathmatcha', 'Editor is not immediately before Settings in PL')
puts 'PASS all build 251 main-menu routes remain intact; editor is before Settings'
app.singleton_class.remove_method(:show_deathmatch_map_editor)

%w[en pl].each do |language|
  GameRoomTestLocalization.use_language(language)
  Dir.mktmpdir('map-editor-binary-', ENV['TMPDIR']) do |root|
    app.define_singleton_method(:data_path) { root }
    plays = []
    app.define_singleton_method(:play_sound_from_asset) do |asset, **options|
      sound = NativeTutorialSound.new
      plays << [asset, options, sound]
      sound
    end
    app.define_singleton_method(:game_room_sound_volume) { |_| 0.5 }
    app.define_singleton_method(:game_room_sound_enabled?) { |_| true }
    storage = editor::Storage.new(app)
    FileUtils.mkdir_p(storage.root)
    empty_path = File.join(storage.root, 'empty.dat')
    File.binwrite(empty_path, ''.b)
    EltenAPI::KeyboardState.reset
    keys = $native_tutorial_driver = DeathmatchSettingsDriver.new
    [:local, :external].each do |source|
      keys.key(0x28).key(0x0D)
      if source == :local
        keys.key(0x28).key(0x0D)
      else
        keys.key(0x0D).key(0x0D) { |form| form.fields[0].set_text(empty_path) }
      end
      keys.key(0x1B) do |form|
        expected = language == 'pl' ? 'Operacja na mapie nie powiodła się:' : 'The map operation failed:'
        assert(form.fields.first.text.start_with?(expected), 'Empty file escaped the localized library error dialog')
      end
    end
    keys.key(0x0D).key(0x0D) do |form|
      form.fields[0].set_text('Rejected loot')
      form.fields[3].set_text((GameRoomDeathmatch::Presents::MAX_SLOTS + 1).to_s)
    end
    keys.key(0x1B) do |form|
      maximum = GameRoomDeathmatch::Presents::MAX_SLOTS
      expected = language == 'pl' ? "Liczba dodatkowych przedmiotów musi być liczbą całkowitą od 0 do #{maximum}." :
        "The extra item count must be a whole number from 0 to #{maximum}."
      assert(form.fields.first.text == expected, 'Binary new-map error lacks the translated loot limit')
      assert(form.fields.first.text.encoding == Encoding::UTF_8, 'Binary loot error is not UTF-8')
    end
    keys.key(0x0D) do |form|
      expected = language == 'pl' ? 'Edytor map Deathmatcha' : 'Deathmatch map editor'
      assert(form.fields.first.header == expected && form.fields.first.options.length == 5, 'Library labels or Close missing')
    end
    keys.key(0x0D) do |form|
      form.fields[0].set_text('Zażółć mapę Ж')
      form.fields[1].set_text('3')
      form.fields[2].set_text('3')
      form.fields[3].set_text('2')
    end
    keys.key(0xBA).key([0x11, 0xA2, 0x53])
    keys.key(nil) do |form|
      grid = form.fields.first
      assert(grid.is_a?(editor::GridField) && grid.label.encoding == Encoding::UTF_8, 'Binary grid label not UTF-8')
      assert((grid.label + ' — wybrane Ж').valid_encoding?, 'Host role text and grid are incompatible')
      tips = grid.get_tips
      expected = language == 'pl' ? 'Zapisz mapę' : 'Save map'
      assert(tips.any? { |tip| tip.include?(expected) }, 'Localized grid help missing')
      form.game_room_hotkey_action(1).call
    end
    keys.key(0x1B).key(0x1B).key(0x1B)
    app.send(:open_main_option, 7)
    keys.finish
    assert(plays.all? { |entry| entry[2].close_count == 1 }, 'Binary editor leaked preview audio')
    assert(File.binread(empty_path).empty?, 'Failed library load overwrote the empty input')
    path = storage.paths.find { |entry| entry != empty_path }
    doc = editor::Storage.new(app).load(path)
    assert(doc.name == 'Zażółć mapę Ж' && doc.loot == 2 && doc.info[:eight_players], 'Native new/save round-trip lost Unicode, loot or spawns')
    assert(keys.forms.all? { |form| form.game_room_program.equal?(app) }, 'Binary modal missing program')
  end
  puts "PASS #{language}: binary sources, native empty-file and loot-limit recovery, new-map/save, UTF-8 labels, shared F1 and return to main menu"
end
