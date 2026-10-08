require_relative '../../lib/deathmatch/map_editor/storage'
root, path, phase = ARGV
program = Struct.new(:data_path).new(root)
editor = GameRoomDeathmatch::MapEditor
storage = editor::Storage.new(program, checkpoint: lambda do |stage, _|
  next unless stage.to_s == phase
  STDOUT.puts('READY')
  STDOUT.flush
  STDIN.gets
end)
document = storage.load(path)
document.paint(0, 0, '36')
storage.save(document, path: path)
