require "tmpdir"
require_relative "../../lib/game_history_navigation"
require_relative "../support/recordings"

def assert(condition, message)
  raise message unless condition
end

entries = [
  GameRoomHistory::Entry.new(text: "Alice created the table.", category: :room),
  GameRoomHistory::Entry.new(text: "Alice: Cześć", category: :chat),
  GameRoomHistory::Entry.new(text: "Alice rolled 6.\nScore: 6.", category: :game)
]
now = Time.new(2026, 10, 2, 14, 5, 6)

Dir.mktmpdir do |directory|
  library = GameRoomRecordings::Library.new(RecordingTest::Program.new(directory), account: 'Alice', current_account: -> { 'Alice' })
  options = {game_name: 'Table history', players: %w[Alice Bob], now: now}
  header = GameRoomRecordings::Document.text_header(**options)
  save = ->(items) { library.save_text(items, **options) }
  body = lambda do |name|
    text = library.read(name).force_encoding(Encoding::UTF_8)
    assert(text.start_with?(header), 'missing library metadata')
    text.delete_prefix(header)
  end
  first, second = save.call(entries), save.call(entries)
  expected = "Alice created the table.\r\nAlice: Cześć\r\nAlice rolled 6.\r\nScore: 6.\r\n".encode(Encoding::UTF_8)

  assert(first.end_with?('.txt') && first != second && library.list.size == 2, 'saving twice overwrote the first library file')
  assert(body.call(first) == expected, "the complete table history was not exported in order")

  # ELTEN loads source strings as ASCII-8BIT, although the bytes are UTF-8.
  # Exporting must not replace each Polish/Czech/Cyrillic byte separately.
  binary_text = "Zażółć — Příliš — Содержание 🎲".b
  binary = save.call([GameRoomHistory::Entry.new(text: binary_text, category: :chat)])
  assert(body.call(binary) == "Zażółć — Příliš — Содержание 🎲\r\n",
    "binary UTF-8 history lost its non-ASCII characters")
  assert(binary_text.encoding == Encoding::ASCII_8BIT, "export changed the original entry")

  mixed = save.call(["One\r\nTwo\rThree\n\n", "", "Cześć".encode("ISO-8859-2")])
  assert(body.call(mixed) == "One\r\nTwo\r\nThree\r\nCześć\r\n",
    "line endings or an explicitly encoded entry were damaged")
  empty = save.call([])
  assert(body.call(empty).empty?, "an empty table gained invented history")
  assert(body.call(first) == expected, "a later export overwrote existing history")
end

puts "Table history export: room, chat and game entries, UTF-8 text and unique filenames: OK"
