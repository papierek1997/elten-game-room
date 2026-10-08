require 'tmpdir'
require_relative '../../support/deathmatch_settings'
require_relative '../../../lib/deathmatch/map_editor/library'

module MapEditorNativeTest
  Editor = GameRoomDeathmatch::MapEditor
  class Program < NativeTutorialProgram
    attr_reader :data_path
    def initialize(path)
      super()
      @data_path = path
    end

    private

    def asset_path(relative)
      File.expand_path(File.join('..', '..', '..', relative), __dir__)
    end
  end

  def self.run(name)
    Dir.mktmpdir('map-editor-native-', ENV['TMPDIR']) do |root|
      program = Program.new(root)
      doc = Editor::Document.new(name: 'Native test', width: 30, height: 20)
      doc.mark_saved
      storage = Editor::Storage.new(program)
      screen = Editor::Screen.new(doc, program: program, storage: storage)
      EltenAPI::KeyboardState.reset
      driver = $native_tutorial_driver = DeathmatchSettingsDriver.new
      yield screen, doc, driver, program, storage
      screen.wait
      driver.finish
      assert(program.plays.all? { |entry| entry[2].close_count == 1 }, 'Preview leaked or closed twice')
      assert(driver.forms.all? { |form| form.game_room_program.equal?(program) }, 'Form lacks its program')
      assert(!driver.forms.any?(&:game_room_hotkeys_active?), 'Native form bindings remain active')
      puts "PASS #{name}"
    end
  end

  run('defect 1: cancellation of every editing modal restores native keys, cursor, document and focus') do |screen, doc, keys|
    original = doc.serialize
    [0x54, 0x58, 0x4D, 0x49, 0x47, [0x11, 0xA2, 0x4F], [0x11, 0xA2, 0x4E]].each_with_index do |code, index|
      keys.key(code).key(0x1B).key(0x27).key(0x43)
      keys.key(0x20) do |form|
        assert(form.fields.first.equal?(screen.field) && form.index == 0, 'Modal did not return to the original grid')
        assert([screen.x, screen.y] == [index + 1, 0], 'Native arrow/C lost cursor after cancel')
        assert(doc.serialize == original && !doc.dirty?, 'Cancelled modal mutated the map')
      end
      keys.key([0x11, 0xA2, 0x5A]) { assert(doc.tile_at(index + 1, 0) == '1', 'Space no longer paints') }
      keys.key(nil) { assert(doc.serialize == original && !doc.dirty?, 'Ctrl+Z did not restore the saved map') }
    end
    keys.key(0x1B)
  end

  run('defect 7: failed local and external opens return to the unchanged working grid') do |screen, doc, keys, _program, storage|
    FileUtils.mkdir_p(storage.root)
    path = File.join(storage.root, 'empty.dat')
    File.binwrite(path, ''.b)
    original = doc.serialize
    [:local, :external, :missing].each_with_index do |source, index|
      keys.key(0xBF)
      if source == :local
        keys.key(0x28).key(0x0D)
      else
        keys.key(0x0D).key(0x0D) do |form|
          form.fields[0].set_text(source == :external ? path : path + '.missing')
        end
      end
      keys.key(0x1B) do |form|
        assert(form.fields.first.text.start_with?('The map operation failed:'), 'Open error did not use the normal message dialog')
      end
      keys.key(0x27).key(0x20) do |form|
        assert(form.fields.first.equal?(screen.field) && screen.x == index + 1, 'Open error lost the active grid or arrow key')
        assert(doc.serialize == original && !doc.dirty?, 'Open error changed the current document')
      end
      keys.key([0x11, 0xA2, 0x5A]) { assert(doc.tile_at(index + 1, 0) == '1', 'Open error disabled painting') }
    end
    keys.key(0x1B) { assert(doc.serialize == original && !doc.dirty?, 'Undo failed after an open error') }
  end

  run('invalid loot shows its limit and preserves the grid before accepting a valid edit') do |screen, doc, keys|
    original = doc.serialize
    maximum = GameRoomDeathmatch::Presents::MAX_SLOTS
    keys.key(0x4C).key(0x0D) { |form| form.fields[0].set_text((maximum + 1).to_s) }
    keys.key(0x1B) do |form|
      assert(form.fields.first.text == "The extra item count must be a whole number from 0 to #{maximum}.", 'Loot error does not explain the runtime limit')
    end
    keys.key(0x27).key(0x4C) do |form|
      assert(form.fields.first.equal?(screen.field) && screen.x == 1, 'Loot error disabled grid input')
      assert(doc.serialize == original && !doc.dirty?, 'Rejected loot changed the map')
    end
    keys.key(0x0D) { |form| form.fields[0].set_text(maximum.to_s) }
    keys.key([0x11, 0xA2, 0x5A]) { assert(doc.loot == maximum, 'Valid loot boundary was not applied') }
    keys.key(0x1B) { assert(doc.serialize == original && !doc.dirty?, 'Loot undo did not restore the map') }
  end

  run('palette preview and modifiers are local; markers, fill, automatic drawing and save work through native input') do |screen, doc, keys, program, storage|
    keys.key(0x54).key(0x28).key(0x20).key(0x0D)
    keys.key(nil) { assert(screen.tile == '2' && program.plays.last.first == 'deathmatch_step_2_1', 'Tile palette selection/preview failed') }
    keys.key([0x11, 0xA2, 0x20])
    keys.key(nil) { assert(!doc.dirty?, 'Ctrl+Space painted unexpectedly') }
    keys.key(0x31).key(0x27).key(0x26).key(0x32).key(0x0D)
    keys.key(nil) { assert(doc.tile_at(0, 0) == '2' && doc.tile_at(1, 1) == '2' && doc.tile_at(2, 1) == '-1', 'Rectangle differs') }
    keys.key(0x58).key(0x28).key(0x28).key(0x0D)
    keys.key(nil) { assert(screen.auto_draw_enabled && doc.tile_at(1, 1) == '2', 'X did not turn on automatic drawing or overwrote a used cell') }
    keys.key(0x27).key(0x5A)
    keys.key(nil) { assert(doc.tile_at(2, 1) == '3' && !screen.auto_draw_enabled, 'Automatic drawing did not use its own tile') }
    keys.key(0x44).key(0x47).key(0x20).key(0x0D)
    keys.key(nil) { assert(doc.entities_at(2, 1).map { |entry| entry[:category] } == [6, 4], 'Door or ambient was not added') }
    keys.key(0x2E).key([0x11, 0xA2, 0x5A])
    keys.key([0x11, 0xA2, 0x53]) { assert(doc.entities_at(2, 1).length == 2, 'Undo did not restore removed objects') }
    keys.key(nil) do
      assert(!doc.dirty? && storage.paths.length == 1 && File.binread(screen.path) == doc.serialize, 'Native save did not write the edited file')
      assert(screen.field.get_tips.any? { |tip| tip.start_with?('Ctrl+S,') }, 'Bound save shortcut absent from F1 help')
    end
    keys.key(0x1B)
  end

  run('missing rectangle corner is one error; decline shrink, confirm shrink, undo; discard prompt is cancellable') do |screen, doc, keys|
    original = doc.serialize
    keys.key(0x31).key(0x0D).key(0x1B)
    keys.key(0x49) { assert(doc.serialize == original, 'Missing marker still filled a rectangle') }
    keys.key(0x0D) do |form|
      form.fields[0].set_text('1')
      form.fields[1].set_text('1')
    end
    keys.key(0x1B)
    keys.key(0x49) { assert(doc.width == 30 && doc.height == 20, 'Declined shrink changed size') }
    keys.key(0x0D) { |form| form.fields[0].set_text('1'); form.fields[1].set_text('1') }
    keys.key(0x28).key(0x0D)
    keys.key([0x11, 0xA2, 0x5A]) { assert(doc.width == 1 && doc.height == 1, 'Confirmed shrink not applied') }
    keys.key(0x20) { assert(doc.serialize == original, 'Undo shrink did not restore exact bytes') }
    keys.key(0x1B).key(0x1B).key(0x27)
    keys.key(0x1B) { assert(screen.x == 1 && doc.dirty?, 'Cancel exit did not preserve editor state') }
    keys.key(0x28).key(0x28).key(0x0D)
  end

  run('H opens the in-editor map guide, which closes back to the unchanged grid') do |screen, doc, keys|
    original = doc.serialize
    keys.key(0x48)
    keys.key(0x1B) do |form|
      text = form.fields.first.text.gsub("\r\n", "\n")
      assert(text.start_with?("Deathmatch map editor\n") && text.include?("Your first map step by step\n") && text.include?('press H on the map'), 'Guide did not show the map editor README section')
      assert(!text.include?('The widget and quick table creation') && text.include?('Files and limits'), 'Guide section boundary is wrong')
    end
    keys.key(0x27).key(0x20) do |form|
      assert(form.fields.first.equal?(screen.field) && screen.x == 1, 'Guide did not return to the grid')
    end
    keys.key([0x11, 0xA2, 0x5A])
    keys.key(nil) { assert(doc.serialize == original && !doc.dirty?, 'Guide changed the map') }
    keys.key(0x1B)
  end

  run('Tab to actions does not leak grid shortcuts; failed save does not close the document') do |screen, doc, keys, _program, storage|
    keys.key(0x09).key(0x27).key(0x43).key(0x20)
    keys.key(0x1B)
    keys.key(nil) { assert(screen.x == 0 && !doc.dirty?, 'Actions button consumed grid input') }
    keys.key([0x10, 0xA0, 0x09]).key(0x20)
    storage.define_singleton_method(:save) { |*_args, **_kwargs| raise IOError, 'Injected storage failure' }
    keys.key(0x1B).key(0x28).key(0x0D).key(0x1B).key(0x27)
    keys.key(0x1B) { assert(screen.x == 1 && doc.dirty?, 'Save error closed or reset the editor') }
    keys.key(0x28).key(0x28).key(0x0D)
  end
end
