require 'tmpdir'
require_relative '../../support/deathmatch_settings'
require EltenTestHost.file('src/ui/controls/static.rb')
Object.const_set(:Static, EltenAPI::Controls::Static) unless defined?(Static)
require_relative '../../support/deathmatch/custom_maps'
require_relative '../../../lib/deathmatch/map_editor/storage'
require_relative '../../../lib/deathmatch/map_editor/screen'
require_relative '../../../lib/game_option_editor'
require_relative '../../../games/deathmatch'

class CustomMapNativeProgram < NativeTutorialProgram
  attr_reader :data_path
  def initialize(path)
    super()
    @data_path = path
  end
end

Dir.mktmpdir('custom-map-native-', ENV['TMPDIR']) do |root|
  program = CustomMapNativeProgram.new(root)
  document = CustomMapFixture.document(name: 'Zażółć — mapa')
  storage = GameRoomDeathmatch::MapEditor::Storage.new(program)
  storage.save(document)
  File.binwrite(File.join(storage.root, 'broken.dat'), ''.b)
  game = GameRoomGames::Deathmatch.new
  alerts = []
  editor = GameRoomOptionEditor.new(program: program, defaults: ->(model, _) { model.default_options },
    remember: ->(*) {}, alert: ->(text) { alerts << text })
  driver = $native_tutorial_driver = DeathmatchSettingsDriver.new
  first_form = nil
  driver.key(0x0D) do |form|
    first_form = form
    map = form.fields.find { |field| field.is_a?(ListBox) && field.header == 'Map' }
    map.index = map.options.index { |label| label.include?('broken') }
    form.index = form.fields.index(form.accept_button)
  end
  driver.key(0x0D) do |form|
    assert(form.equal?(first_form), 'invalid map rebuilt the form')
    assert(alerts.length == 1 && alerts.first.include?('missing, damaged'), 'invalid file has no controlled error')
    map = form.fields.find { |field| field.is_a?(ListBox) && field.header == 'Map' }
    map.index = map.options.index { |label| label.include?('Zażółć — mapa (my map)') }
    assert(map.options.fetch(map.value).include?('Zażółć'), 'native focus/state lost Unicode')
    form.index = form.fields.index(form.accept_button)
  end
  result = editor.edit(game, creating_table: true)
  driver.finish
  assert(GameRoomDeathmatch::CustomMaps.custom?(result[:game_options]['map']), 'native form did not select custom map')
  assert(game.validation_error(result[:game_options]).nil?, 'native result has no map bytes')

  screen = GameRoomDeathmatch::MapEditor::Screen.new(document, program: program, storage: storage)
  driver = $native_tutorial_driver = DeathmatchSettingsDriver.new
  original = document.serialize
  driver.key([0x10, 0xA0, 0x43])
  driver.key(0x1B) do |form|
    text = form.fields.first.text
    size = GameRoomDeathmatch::CustomMaps.build(original).compressed_bytes
    assert(text.include?("Online play: Fits. Compressed map data: #{size} of 3072 bytes."), 'Shift+C lacks measured byte budget')
  end
  driver.key(0x27).key(0x1B) do |form|
    assert(form.fields.first.equal?(screen.field) && screen.x == 1, 'Shift+C lost grid input')
    assert(document.serialize == original, 'information changed the map')
  end
  screen.wait
  driver.finish
end
puts 'PASS native custom maps: create, invalid-map retry, Unicode, Shift+C byte budget and preserved grid'
