require_relative '../../support/deathmatch_map_editor'
require_relative '../../../lib/deathmatch/presents'

module MapEditorTest
  test('defect 7: loading an empty DAT file reports invalid input instead of crashing') do
    Dir.mktmpdir('map-editor-empty-', ENV['TMPDIR']) do |directory|
      store = Storage.new(Struct.new(:data_path).new(directory))
      FileUtils.mkdir_p(store.root)
      path = File.join(store.root, 'empty.dat')
      File.binwrite(path, ''.b)
      equal([path], store.paths)
      reject { store.load(path) }
      equal(''.b, File.binread(path))
    end
  end

  test('saved new and edited loot boundaries are accepted by the runtime') do
    Dir.mktmpdir('map-editor-loot-', ENV['TMPDIR']) do |directory|
      store = Storage.new(Struct.new(:data_path).new(directory))
      [0, GameRoomDeathmatch::Presents::MAX_SLOTS].each do |count|
        doc = Document.new(name: 'Loot', width: 3, height: 3, loot: count)
        doc.fill_unused('15')
        path = store.save(doc)
        data = RTRMapImporter.parse(File.binread(path), source_file: path)
        map = GameRoomDeathmatch::Maps::Map.new(data)
        equal(count, GameRoomDeathmatch::Presents.count(map))
        equal(8, map.spawns.length)
        doc.set_loot(GameRoomDeathmatch::Presents::MAX_SLOTS - count)
        store.save(doc, path: path)
        data = RTRMapImporter.parse(File.binread(path), source_file: path)
        equal(doc.loot, GameRoomDeathmatch::Presents.count(GameRoomDeathmatch::Maps::Map.new(data)))
      end
    end
  end

  test('saving a loaded historical loot header never silently changes its value') do
    Dir.mktmpdir('map-editor-historical-loot-', ENV['TMPDIR']) do |directory|
      store = Storage.new(Struct.new(:data_path).new(directory))
      raw = "Historical\r\n0\r\n0\r\n00129\r\n-1\r\n"
      path = store.save(Document.parse(raw))
      equal(raw.b, File.binread(path))
      doc = store.load(path)
      doc.paint(0, 0, '1')
      store.save(doc, path: path)
      equal('00129', RTRMapImporter.parse(File.binread(path), source_file: path)[:loot_header])
    end
  end

  test('defect 6: explicit save verifies temp then backs up old bytes before atomic replacement') do
    Dir.mktmpdir('map-editor-', ENV['TMPDIR']) do |directory|
      program = Struct.new(:data_path).new(directory)
      phases = []
      store = Storage.new(program, checkpoint: ->(phase, path) { phases << [phase, File.exist?(path) && File.binread(path)] })
      doc = document(3, 3)
      doc.fill_unused('15')
      path = store.save(doc)
      first = File.binread(path)
      equal(File.expand_path(File.join(directory, 'rtr_maps')), File.dirname(path))
      equal(8, GameRoomDeathmatch::Maps::Map.new(RTRMapImporter.parse(first, source_file: path)).spawns.length)
      assert(!doc.dirty?, 'Successful save did not mark clean')
      doc.paint(0, 0, '36')
      phases.clear
      store.save(doc, path: path)
      equal(first, File.binread(path + '.bak'))
      equal([:written, :verified, :backed_up, :renamed], phases.map(&:first))
      assert(phases.first(3).all? { |_, bytes| bytes == first }, 'Old target changed before atomic rename')
      equal(doc.serialize, File.binread(path))
      equal(doc.serialize, store.load(path).serialize)
      equal([path], store.paths)
    end
  end

  test('defect 6: failures at each save boundary leave the old map usable and the edit dirty') do
    [:written, :verified, :backed_up].each do |failure|
      Dir.mktmpdir('map-editor-failure-', ENV['TMPDIR']) do |directory|
        program = Struct.new(:data_path).new(directory)
        doc = document
        path = Storage.new(program).save(doc)
        first = File.binread(path)
        doc.paint(0, 0, '1')
        store = Storage.new(program, checkpoint: ->(phase, _path) { raise IOError, 'Injected failure' if phase == failure })
        reject { store.save(doc, path: path) }
        equal(first, File.binread(path))
        equal(first, Storage.new(program).load(path).serialize)
        assert(doc.dirty?, 'Failed save marked document clean')
      end
    end
  end

  test('safe names stay under user data; new documents never overwrite a namesake or original') do
    Dir.mktmpdir('map-editor-paths-', ENV['TMPDIR']) do |directory|
      store = Storage.new(Struct.new(:data_path).new(directory))
      ['../CON', 'NUL.dat', 'a/b:c?*', 'Żółć', ' .. ', 'COM1', 'x' * 300].each do |name|
        doc = Document.new(name: name, width: 1, height: 1)
        path = store.save(doc)
        equal(File.expand_path(File.join(directory, 'rtr_maps')), File.dirname(path))
        assert(File.basename(path).match?(/\A[^\\\/:*?"<>|]+\.dat\z/), 'Unsafe file name')
        second = store.save(doc)
        assert(second != path, 'A new map overwrote a namesake')
        reject { store.save(doc, path: File.join(directory, 'outside.dat')) }
      end
    end
  end
  finish
end
