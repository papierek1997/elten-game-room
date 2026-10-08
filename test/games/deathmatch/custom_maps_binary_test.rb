ENV['ELTEN_TEST_NATIVE_UI'] = '1'
require 'tmpdir'
require_relative '../../support/binary_rules_load'
require_relative '../../support/deathmatch_settings'
require EltenTestHost.file('src/ui/controls/static.rb')
Object.const_set(:Static, EltenAPI::Controls::Static) unless defined?(Static)
require_relative '../../support/deathmatch/custom_maps'
require_relative '../../../lib/table_variant'

%w[en pl ru].each do |language|
  GameRoomTestLocalization.use_language(language)
  door_error = GameRoomGames::Deathmatch.new.custom_map_error('doors')
  assert(door_error.include?('256') && door_error.include?(language == 'pl' ? 'drzwi' : 'doors'),
    'Runtime door budget error is untranslated or missing its bound')
  assert(door_error.encoding == Encoding::UTF_8, 'Runtime door error is not UTF-8')
  Dir.mktmpdir('custom-map-binary-', ENV['TMPDIR']) do |root|
    program = NativeTutorialProgram.new
    program.define_singleton_method(:data_path) { root }
    document = CustomMapFixture.document(name: 'Zażółć — Ж')
    storage = GameRoomDeathmatch::MapEditor::Storage.new(program)
    storage.save(document)
    game = GameRoomGames::Deathmatch.new
    editor = GameRoomOptionEditor.new(program: program, defaults: ->(model, _) { model.default_options },
      remember: ->(*) {}, alert: ->(text) { raise text })
    EltenAPI::KeyboardState.reset
    keys = $native_tutorial_driver = DeathmatchSettingsDriver.new
    keys.key(0x0D) do |form|
      map = form.fields.find { |field| field.is_a?(ListBox) && field.options.any? { |label| label.include?('Zażółć — Ж') } }
      index = map.options.index { |label| label.include?('Zażółć — Ж') }
      label = map.options.fetch(index)
      suffix = language == 'pl' ? '(moja mapa)' : '(my map)'
      assert(label.include?(suffix) && label.encoding == Encoding::UTF_8, 'custom label lost encoding or translation')
      count = language == 'pl' ? 'rekomendowane dla 2 osób' : 'recommended for 2 players'
      assert(label.end_with?(count), 'fixed-count local recommendation used a range')
      map.index = index
      map.focus
      form.index = form.fields.index(form.accept_button)
    end
    selected = editor.edit(game, creating_table: true)
    keys.finish
    assert(game.validation_error(selected[:game_options]).nil?, 'binary form lost map content')
    keys = $native_tutorial_driver = DeathmatchSettingsDriver.new
    keys.key(0x0D) do |form|
      map = form.fields.find { |field| field.is_a?(ListBox) && field.options.any? { |label| label.include?('Zażółć — Ж') } }
      label = map.options.fetch(map.value)
      expected = language == 'pl' ? 'Zażółć — Ж (własna mapa), rekomendowane dla 2 osób' :
        'Zażółć — Ж (custom map), recommended for 2 players'
      assert(label == expected && label.encoding == Encoding::UTF_8, 'received map label lost neutrality, count or Unicode')
      map.focus
      form.index = form.fields.index(form.accept_button)
    end
    received = editor.edit(game, initial_options: selected[:game_options])
    keys.finish
    assert(received == selected[:game_options], 'received map options changed during editing')
    public_options = received.reject { |key, _| key == GameRoomSessionContent::OPTION_KEY }
    neutral = language == 'pl' ? 'Własna mapa' : 'Custom map'
    choice = game.effective_option_definitions(public_options).find { |definition| definition.key == 'map' }.
      choices.find { |item| item.value == public_options['map'] }
    assert(choice.label == neutral && choice.label.encoding == Encoding::UTF_8, 'unhydrated binary label is not neutral UTF-8')
    notification = GameRoomTableVariant.text(game, GameRoomTableVariant.payload(game, received))
    assert(notification.include?(neutral), "binary notification does not use the translated neutral map label: #{notification}")
    screen = GameRoomDeathmatch::MapEditor::Screen.new(document, program: program, storage: storage)
    keys = $native_tutorial_driver = DeathmatchSettingsDriver.new
    keys.key([0x10, 0xA0, 0x43]).key(0x1B) do |form|
      text = form.fields.first.text
      expected = language == 'pl' ? 'Skompresowane dane mapy:' : 'Compressed map data:'
      assert(text.include?(expected) && text.include?('3072'), 'binary Shift+C lacks translated byte budget')
      assert(text.encoding == Encoding::UTF_8, 'binary information is not UTF-8')
    end
    keys.key(0x1B)
    screen.wait
    keys.finish
  end
end
puts 'PASS binary custom-map native forms and Shift+C: EN, PL, untranslated EN with RU host, Unicode and embedded content'
