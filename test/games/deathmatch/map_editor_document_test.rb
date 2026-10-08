require_relative '../../support/deathmatch_map_editor'
require_relative '../../../lib/deathmatch/presents'

module MapEditorTest
  test('new and edited loot counts respect runtime limits without mutating rejected edits') do
    maximum = GameRoomDeathmatch::Presents::MAX_SLOTS
    doc = document
    doc.mark_saved
    before = [doc.serialize, doc.revision, doc.undo_count, doc.dirty?]
    [-1, maximum + 1, 10**30, 1.5, '1', nil].each do |value|
      reject { Document.new(name: 'Loot', width: 1, height: 1, loot: value) }
      reject { doc.set_loot(value) }
      equal(before, [doc.serialize, doc.revision, doc.undo_count, doc.dirty?])
    end
    [0, maximum].each do |value|
      equal(value, Document.new(name: 'Loot', width: 1, height: 1, loot: value).loot)
      doc.set_loot(value)
      equal(value, doc.loot)
      doc.undo
      equal(before, [doc.serialize, doc.revision, doc.undo_count, doc.dirty?])
    end
  end

  test('loaded loot headers remain lossless until explicitly edited and are restored by undo') do
    %w[0003 00129 1000000000000000000000000000000].each do |header|
      raw = "Historical\n0\n0\n#{header}\n-1\n"
      doc = Document.parse(raw)
      equal(raw.b, doc.serialize)
      reject { doc.set_loot(GameRoomDeathmatch::Presents::MAX_SLOTS + 1) }
      equal(raw.b, doc.serialize)
      doc.set_loot(GameRoomDeathmatch::Presents::MAX_SLOTS)
      equal(GameRoomDeathmatch::Presents::MAX_SLOTS, doc.loot)
      doc.undo
      equal(raw.b, doc.serialize)
      assert(!doc.dirty?, 'Undo did not restore the loaded header revision')
    end
  end

  test('defect 2: fill unused changes only -1 cells and reports the exact count') do
    doc = document
    doc.paint(0, 0, '0')
    doc.paint(1, 1, '2')
    equal(14, doc.fill_unused('3'))
    equal('0', doc.tile_at(0, 0))
    equal('2', doc.tile_at(1, 1))
    equal(0, doc.fill_unused('4'))
    doc.undo
    equal('-1', doc.tile_at(3, 3))
  end

  test('defect 3: row and column fills are distinct x-major edits') do
    doc = document
    equal(4, doc.fill_row(2, '4'))
    equal(4, doc.fill_column(1, '5'))
    equal('4', doc.tile_at(0, 2))
    equal('5', doc.tile_at(1, 0))
    equal('-1', doc.tile_at(0, 1))
  end

  test('defect 4: coordinate zero and maximum inclusive; reject outside without editing') do
    doc = document
    doc.paint(0, 0, '1')
    doc.paint(3, 3, '2')
    before = doc.serialize
    [[-1, 0], [0, -1], [4, 0], [0, 4], [0.5, 0]].each do |x, y|
      reject { doc.paint(x, y, '3') }
      equal(before, doc.serialize)
    end
  end

  test('defect 5: two explicit corners are required; reversed corners fill identically') do
    doc = document
    before = doc.serialize
    reject { doc.fill_rectangle(nil, [2, 2], '3') }
    reject { doc.fill_rectangle([0, 0], nil, '3') }
    equal(before, doc.serialize)
    equal(9, doc.fill_rectangle([2, 2], [0, 0], '3'))
    equal('3', doc.tile_at(0, 0))
    equal('-1', doc.tile_at(3, 3))
    doc.undo
    equal(before, doc.serialize)
  end

  test('defect 7: header and grid validation rejects corruption instead of guessing') do
    ['', "Name\n1001\n0\n0\n", "Name\n-1\n0\n0\n", "Name\n1\n1\n0\n1\n", "\xFF\n0\n0\n0\n1".b].each do |raw|
      reject { Document.parse(raw) }
    end
    doc = Document.new(name: 'Limits', width: 1001, height: 1)
    equal(1001, doc.width)
    reject { Document.new(name: 'Too large', width: 1002, height: 1) }
    reject { doc.rename("Name\nnew header") }
  end

  test('defect 8: dynamic entity lists have a checked capacity and preserve older categories') do
    raw = "Objects\r\n2\r\n2\r\n0\r\n" + (['1'] * 9).join("\r\n") + "\r\n1\r\nlegacy\r\n0\r\n0\r\nweird\r\n6\r\nbad\r\n"
    doc = Document.parse(raw)
    equal(raw.b, doc.serialize)
    equal(1, doc.entities_at(0, 0).first[:category])
    (Document::ENTITY_LIMIT - 1).times { doc.add_ambient(1, 1, 'airloop') }
    before = doc.serialize
    reject { doc.add_ambient(1, 1, 'birdsoutside') }
    equal(before, doc.serialize)
    equal(1, doc.remove_entities(0, 0))
    assert(doc.serialize.end_with?("weird\r\n6\r\nbad\r\n"), 'Malformed tail was repaired')
    doc.undo
    equal(before, doc.serialize)
  end

  test('defect 9: shrink needs explicit consent for lost cells or entities; undo restores bytes') do
    doc = document
    doc.add_ambient(3, 3, 'airloop')
    doc.paint(3, 2, '15')
    before = doc.serialize
    equal({cells: 12, entities: 1}, doc.resize_loss(2, 2))
    reject { doc.resize(2, 2) }
    equal(before, doc.serialize)
    doc.resize(2, 2, allow_loss: true)
    equal([2, 2, []], [doc.width, doc.height, doc.entities_at(3, 3)])
    doc.undo
    equal(before, doc.serialize)
    doc.resize(5, 6)
    equal('15', doc.tile_at(3, 2))
    equal('-1', doc.tile_at(4, 5))
    doc.resize(1, 1, allow_loss: true)
    equal([1, 1], [doc.width, doc.height])
  end

  test('door record order, unknown tokens and tail survive adjacent edits and undo') do
    raw = "Odd\n1\n1\n03\n01\n-\n-11\n36\n6\n0\n1\nhdoor\ninvalid\n4\nsobj8\n0\n1"
    doc = Document.parse(raw)
    equal(raw.b, doc.serialize)
    doc.paint(0, 0, '2')
    equal('-', doc.tile_at(0, 1))
    equal('-11', doc.tile_at(1, 0))
    equal('hdoor', doc.entities_at(1, 0).first[:label])
    doc.toggle_door(0, 0)
    equal([6, 'hdoor', 0, 0], doc.entities_at(0, 0).first.values_at(:category, :label, :x, :y))
    doc.toggle_door(0, 0)
    equal([], doc.entities_at(0, 0))
    3.times { doc.undo }
    equal(raw.b, doc.serialize)
  end

  test('new map uses CRLF without BOM and bounded delta undo tracks saved state') do
    doc = document
    assert(doc.dirty?, 'New unsaved map was clean')
    raw = doc.serialize
    assert(raw.end_with?("\r\n") && !raw.start_with?("\xEF\xBB\xBF".b), 'Wrong file encoding')
    doc.mark_saved
    assert(!doc.dirty?, 'Saved revision still dirty')
    doc.rename('Changed')
    doc.undo
    assert(!doc.dirty?, 'Undo did not reach saved revision')
    equal(raw, doc.serialize)
    80.times { |n| doc.set_loot(n) }
    equal(Document::UNDO_LIMIT, doc.undo_count)
    equal(50, Document::UNDO_LIMIT)
    reject { doc.paint(0, 0, '37') }
    reject { doc.set_loot(-1) }
  end

  test('information uses uncorrected edited geometry, connected area and actual eight spawns') do
    doc = document(30, 20)
    doc.fill_unused('1')
    info = doc.info
    equal([600, 600, true, 2], info.values_at(:walkable, :largest, :eight_players, :recommended_max))
    doc.fill_column(15, '0')
    info = doc.info
    equal([580, 300, true, 2], info.values_at(:walkable, :largest, :eight_players, :recommended_max))
    tiny = document(1, 1)
    equal(false, tiny.info[:eight_players])
  end
  finish
end
