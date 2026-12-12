require_relative '../../lib/table_control'
Record = Struct.new(:sequence, :sender, :packet)
anchor = nil
records = Array.new(80) do |i|
  roster = i.even? ? %w[A B] : %w[A C]
  roster += ['D'] if i % 7 == 0
  owner = i % 3 == 2 ? 'C' : 'A'
  data = {'session_id' => i % 3, 'players' => roster, 'controllers' => {}, 'owner' => owner,
    'previous' => anchor, 'from' => i.zero? ? 4 : 0}
  row = Record.new(8 + i * 2, owner, {'kind' => 'table_control', 'data' => data})
  anchor = GameRoomTableControl.anchor(row)
  row
end
ledger = GameRoomTableControl.new(founder: 'Bob', records: records.reverse, anchor: anchor)
raise unless ledger.complete
untrusted = GameRoomTableControl.new(founder: 'Bob', records: records.drop(1), anchor: anchor)
raise if untrusted.complete || untrusted.players(1, initial: %w[A E]) != %w[A E]
scans = 0
ledger.records.define_singleton_method(:select) { |&block| scans += 1; super(&block) }
(1..170).each do |position|
  owner = records.reverse.find { |r| (r.packet['data']['from'].zero? ? r.sequence : r.packet['data']['from']) <= position }
  raise 'owner changed' unless ledger.owner_at(position) == (owner&.sender || 'Bob')
  [0,1,2,3].product([%w[A E], %w[A E F]]).each do |seat, initial|
    prefix = records.select do |r|
      r.sequence < position && r.packet['data']['session_id'] == seat && r.packet['data']['players'].size == initial.size
    end
    expected = prefix.last&.packet&.dig('data','players') || initial
    actual = ledger.players(seat, initial: initial, before: position)
    raise 'wrong people or mutable seats exposed' unless actual == expected && !actual.equal?(expected)
    actual.clear
  end
end
raise "Copied the whole ledger #{scans} times while looking up previous seats" unless scans.zero?
puts 'PASS immutable authenticated seating for each historical prefix'
