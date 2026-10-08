require 'json'
require_relative '../../support/deathmatch_settings'
require_relative '../../../lib/deathmatch/map_editor/screen'

editor = GameRoomDeathmatch::MapEditor
record = GameRoomDeathmatch::MapData::RECORDS.find { |data| data[:width] == 500 && data[:height] == 500 }
raise 'Missing original 500 by 500 map' unless record
raw = RTRMapImporter.rebuild(record)
clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
started = clock.call
doc = editor::Document.parse(raw)
open_seconds = clock.call - started
tiles = doc.instance_variable_get(:@tiles)
original_hash = Digest::SHA256.hexdigest(doc.serialize)
program = NativeTutorialProgram.new
screen = editor::Screen.new(doc, program: program, storage: nil)
keys = $native_tutorial_driver = DeathmatchSettingsDriver.new
EltenAPI::KeyboardState.reset
geometry_calls = 0
trace = TracePoint.new(:call) do |event|
  geometry_calls += 1 if event.defined_class == GameRoomDeathmatch::Maps::Map ||
    (event.defined_class == editor::Document && [:serialize, :info].include?(event.method_id))
end
previous = nil
durations = []
keys.advance = lambda do
  now = clock.call
  durations << now - previous if previous
  previous = now
end
keys.key(nil) { trace.enable }
250.times do
  keys.key(0x27)
  keys.key(0x25)
end
keys.key(nil) { trace.disable }
keys.key(0x1B)
screen.wait
keys.finish
raise 'Navigation cloned or changed the grid' unless tiles.equal?(doc.instance_variable_get(:@tiles)) && original_hash == Digest::SHA256.hexdigest(doc.serialize)
raise 'Cursor movement recomputed geometry or serialized the document' unless geometry_calls.zero?
sorted = durations.sort
metrics = {source: record[:source_file], dimensions: [doc.width, doc.height], open_seconds: open_seconds,
  native_frames: durations.length, frame_p95_seconds: sorted[(sorted.length * 0.95).floor],
  max_frame_seconds: sorted.last, geometry_calls: geometry_calls, dirty: doc.dirty?}
puts JSON.generate(metrics)
raise '500 by 500 editor opening exceeded five seconds' if open_seconds > 5
raise '500 by 500 native cursor frames exceeded 100 ms at p95' if metrics[:frame_p95_seconds] > 0.1
puts 'PASS actual largest original map opens and native cursor navigation performs no full-grid work'
