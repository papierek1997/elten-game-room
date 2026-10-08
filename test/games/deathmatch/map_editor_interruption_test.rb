require 'timeout'
require 'rbconfig'
require_relative '../../support/deathmatch_map_editor'

module MapEditorTest
  test('defect 6: hard-killed writers leave the old target intact before atomic rename') do
    %w[written verified backed_up].each do |phase|
      Dir.mktmpdir('map-editor-kill-', ENV['TMPDIR']) do |root|
        store = Storage.new(Struct.new(:data_path).new(root))
        doc = document
        doc.fill_unused('1')
        path = store.save(doc)
        before = File.binread(path)
        output, writer = IO.pipe
        reader, input = IO.pipe
        pid = Process.spawn(RbConfig.ruby, File.expand_path('../../support/map_editor_save_child.rb', __dir__),
          root, path, phase, in: reader, out: writer)
        reader.close
        writer.close
        begin
          ready = Timeout.timeout(15) { output.gets }
          equal("READY\n", ready)
          Process.kill('KILL', pid)
          Process.wait(pid)
          pid = nil
          equal(before, File.binread(path))
          equal(before, store.load(path).serialize)
          equal(before, File.binread(path + '.bak')) if phase == 'backed_up'
          equal(8, GameRoomDeathmatch::Maps::Map.new(RTRMapImporter.parse(before, source_file: 'editor.dat')).spawns.length)
          puts "PASS real writer terminated at #{phase}; previous map is byte-identical and playable"
        ensure
          if pid
            Process.kill('KILL', pid) rescue nil
            Process.wait(pid) rescue nil
          end
          input.close
          output.close
        end
      end
    end
  end
  finish
end
