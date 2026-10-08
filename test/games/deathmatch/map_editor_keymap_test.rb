require 'tmpdir'
require_relative '../../support/deathmatch_settings'
require_relative '../../../lib/deathmatch/map_editor/library'

editor = GameRoomDeathmatch::MapEditor
Dir.mktmpdir('map-editor-keys-', ENV['TMPDIR']) do |root|
  program = NativeTutorialProgram.new
  program.define_singleton_method(:data_path) { root }
  doc = editor::Document.new(name: 'Original keys', width: 30, height: 20)
  doc.paint(11, 1, '36')
  doc.mark_saved
  screen = editor::Screen.new(doc, program: program, storage: editor::Storage.new(program))
  EltenAPI::KeyboardState.reset
  keys = $native_tutorial_driver = DeathmatchSettingsDriver.new
  keys.key(nil) { SpeechOutput.reset }
  keys.key([0x11, 0xA2, 0x27]).key(0x26)
  keys.key(nil) do
    assert([screen.x, screen.y] == [10, 1], 'Ctrl+Right must move ten cells')
    assert(SpeechOutput.calls.empty?, 'Movement unexpectedly speaks')
  end
  keys.key(0x5A).key(0x27).key(0x27).key(0x5A)
  keys.key(nil) do
    assert(doc.tile_at(11, 1) == '36', 'Automatic drawing overwrote a used tile')
    assert(doc.tile_at(12, 1) == '1', 'Automatic drawing did not paint an unused tile')
  end
  keys.key(0x24).key(0x31).key(0x23).key(0x32).key(0x0D)
  keys.key(nil) do
    assert([screen.x, screen.y] == [29, 1], 'Home/End did not reach row edges')
    assert((0...30).all? { |x| doc.tile_at(x, 1) == '1' }, 'Enter must fill the rectangle')
  end
  keys.key(0x47).key(0x1B).key(0xBF).key(0x1B)
  keys.key(0x4C).key(0x1B).key(0x4E).key(0x1B)
  keys.key(0x44).key(0x52)
  keys.key(nil) { assert(doc.entities_at(29, 1).empty?, 'R must remove objects, not fill rectangles') }
  keys.key([0x10, 0xA0, 0x43]).key(0x1B)
  keys.key([0x11, 0xA2, 0x53]).key(0x1B)
  screen.wait
  keys.finish
  assert(program.plays.all? { |entry| entry[2].close_count == 1 }, 'Preview handles leaked')
end
puts 'PASS original keymap, silent navigation, large steps, edges, unset-only automatic drawing and information'
