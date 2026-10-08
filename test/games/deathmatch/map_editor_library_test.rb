require 'tmpdir'
require_relative '../../support/deathmatch_settings'
require_relative '../../../lib/deathmatch/map_editor/library'

editor = GameRoomDeathmatch::MapEditor
Dir.mktmpdir('map-editor-library-', ENV['TMPDIR']) do |root|
  program = NativeTutorialProgram.new
  program.define_singleton_method(:data_path) { root }
  store = editor::Storage.new(program)
  keys = $native_tutorial_driver = DeathmatchSettingsDriver.new
  EltenAPI::KeyboardState.reset
  keys.key(0x28).key(0x28).key(0x0D)
  raw = nil
  keys.key(0x0D) do |form|
    list = form.fields.first
    assert(list.options.length == 41, 'Original map picker must offer all 41 raw originals, not legacy/generated geometry')
    list.index = list.options.index { |label| label.end_with?('(squaremap.dat)') }
    source = GameRoomDeathmatch::MapData::RECORDS.find { |data| data[:source_file] == 'squaremap.dat' }
    raw = RTRMapImporter.rebuild(source)
  end
  keys.key([0x11, 0xA2, 0x53]).key(0x1B).key(0x1B)
  editor::Library.new(program).wait
  keys.finish
  assert(store.paths.length == 1 && File.binread(store.paths.first) == raw, 'Original copy did not preserve exact bytes')
  assert(program.plays.all? { |entry| entry[2].close_count == 1 }, 'Original map library leaked preview audio')
  puts 'PASS native library: exactly 41 raw originals, explicit local copy and unchanged bytes'

  odd_path = File.join(root, 'external.dat')
  odd = "Unknown\n1\n1\n0\n-\n1\n-11\n1\nstrange\nrecord\n"
  File.binwrite(odd_path, odd)
  clean = editor::Document.new(name: 'Keep me', width: 3, height: 3)
  clean.mark_saved
  screen = editor::Screen.new(clean, program: program, storage: store)
  keys = $native_tutorial_driver = DeathmatchSettingsDriver.new
  EltenAPI::KeyboardState.reset
  keys.key(0xBF).key(0x0D)
  keys.key(0x0D) { |form| form.fields[0].set_text(odd_path) }
  summaries = 0
  keys.key(0x1B) do |form|
    assert(form.fields.first.text.include?('warnings'), 'No single warning summary after in-editor open')
    summaries += 1
  end
  keys.key([0x11, 0xA2, 0x53]).key(0x1B)
  screen.wait
  keys.finish
  assert(summaries == 1 && File.binread(odd_path) == odd, 'Loading repaired or overwrote the external original')
  assert(screen.path != odd_path && File.binread(screen.path) == odd, 'External map was not saved as an unchanged local copy')
  puts 'PASS in-editor external open: one warning summary, unchanged source and lossless local copy'
end
