require_relative '../../../lib/deathmatch/progression_store'

module DeathmatchProgressionTest
  extend self
  P = GameRoomDeathmatch::Progression
  L = GameRoomDeathmatch::ProgressionLedger
  def assert(value, description)
    raise description unless value
  end
  def rejects(description)
    begin
      yield
    rescue ArgumentError, IOError
      return
    end
    raise description
  end
  def row(id, kind: 'kill', base: 8, private_room: false, bots: false, humans: 2, day: '2026-10-09', victim: 'opponent')
    {'__id' => id, 'event_key' => P.event_key('match', id, 'player', kind), 'account' => 'player',
      'day' => day, 'season' => P.season(day), 'kind' => kind,
      'payload' => JSON.generate(base: (base * P::SCALE).to_i, private: private_room, bots: bots, humans: humans, victim: victim)}
  end

  [[-41,3],[-40,6],[-20,6],[-19,8],[0,8],[1,9],[9,9],[10,10],[20,10]].each do |difference, expected|
    assert(P.kill_xp(100, 100 + difference) == expected, "Kill level boundary #{difference}")
  end
  [[1,100],[75,100],[76,90],[100,90],[101,70],[150,70],[151,50]].each do |ordinal, expected|
    assert(P.farm_percent(ordinal) == expected, "Farming boundary #{ordinal}")
  end
  ledger = L.new((1..151).map { |id| row(id) })
  assert(ledger.total == (75 * 8 + 25 * 7.2 + 50 * 5.6 + 4) * P::SCALE, 'Daily pair reduction')
  assert(ledger.add(row(152, day: '2026-10-10')) == 8 * P::SCALE, 'New day did not reset farming')
  assert(ledger.add(row(153, victim: 'other')) == 8 * P::SCALE, 'Different victim inherited reduction')
  same = row(153, victim: 'other').merge('__id' => 154)
  assert(ledger.add(same).zero?, 'Duplicate increased XP')
  conflict = row(153, base: 10, victim: 'other').merge('__id' => 155)
  assert(ledger.add(conflict).zero? && ledger.conflicts == [same['event_key']], 'First server row did not win a conflict')
  rejects('Malformed duplicate was silently accepted') { ledger.add(same.merge('payload' => 'broken')) }
  rejects('Mixed accounts') { L.new([row(1), row(2).merge('account' => 'other')]) }
  rejects('Corrupt row') { L.new([nil]) }
  rejects('Out of order') { ledger.add(row(160, victim: 'new').merge('__id' => 9)) }
  private_assist = L.new([row(1, kind: 'assist', base: 0.75, private_room: true)])
  assert(private_assist.total == 3750 && P.display(private_assist.total) == '0.375', 'Lost fractional private assist')
  [row(1, bots: true), row(2, humans: 1)].each { |entry| assert(L.new([entry]).total.zero?, 'Ineligible room gained XP') }
  assert(L.new([row(1, bots: true), row(2)]).total == 8 * P::SCALE, 'Removing bots failed to enable XP')

  activity = L.new((1..210).map { |id| row(id, kind: 'active', base: 1, private_room: true) })
  assert(activity.total == 100 * P::SCALE, 'Daily credited activity cap')
  assert(activity.add(row(211, kind: 'active', base: 1, day: '2026-10-10')) == P::SCALE, 'Activity cap crossed days')
  assert(P.level(199 * P::SCALE)[:level] == 1 && P.level(200 * P::SCALE)[:level] == 2, 'Main threshold')
  assert(P.level(50 * P::SCALE, seasonal: true)[:level] == 2, 'Season is not four times faster')
  assert(P.professions(24) == ['soldier'] && P.professions(25) == %w[soldier berserker], 'Level 25 unlock')
  assert(P.professions(50).include?('partisan') && P.professions(75).include?('mercenary'), 'Further unlocks')
  {'2026-02-28'=>'2025-winter', '2026-03-01'=>'2026-spring', '2026-06-01'=>'2026-summer',
    '2026-09-01'=>'2026-autumn', '2026-12-01'=>'2026-winter', '2027-01-01'=>'2026-winter'}.each do |date, season|
    assert(P.season(date) == season, "Season #{date}")
  end
  assert(P.day(Time.utc(2026, 6, 1, 21, 59, 59).to_i) == '2026-06-01', 'Summer midnight before')
  assert(P.day(Time.utc(2026, 6, 1, 22).to_i) == '2026-06-02', 'Summer midnight after')
  assert(P.day(Time.utc(2026, 12, 1, 23).to_i) == '2026-12-02', 'Winter midnight')
  seasonal = L.new([row(1, base: 8, day: '2026-08-31'), row(2, base: 10, day: '2026-09-01')]).profile('2026-09-01')
  assert(seasonal[:total] == 18 * P::SCALE && seasonal[:seasonal][:progress] == 10 * P::SCALE, 'Season reset also reset main XP')
  assert(seasonal[:season_totals]['2026-summer'] == 8 * P::SCALE, 'Prior season lost')
  assert(!L.valid?(row(1).merge('payload' => JSON.generate(base: 123, private: false, bots: false, humans: 2, victim: 'opponent'))), 'Arbitrary kill reward')

  class Table
    attr_accessor :rows, :lose_ack, :fail_page
    attr_reader :inserts, :selects
    def initialize(rows = [])
      @rows, @inserts, @selects = rows, 0, []
    end
    def select(where:, order:, limit:)
      @selects << where
      raise IOError, 'Disconnected' if @fail_page && @selects.length == @fail_page
      values = rows.select do |row|
        where.all? { |key, value| value.is_a?(Hash) ? row[key] > value.fetch('gt') : row[key] == value }
      end
      values.sort_by { |row| row['__id'] }.first([limit, 2].min)
    end
    def insert(values)
      @inserts += 1
      value = values.merge('__id' => (rows.map { |row| row['__id'] }.max || 0) + 1)
      @rows << value
      if @lose_ack
        @lose_ack = false
        raise IOError, 'Acknowledgement lost'
      end
      value
    end
  end
  table = Table.new((1..5).map { |id| row(id) })
  store = GameRoomDeathmatch::ProgressionStore.new(nil, app_uuid: 'diagnostic', table: table)
  assert(store.read('PLAYER').size == 5 && table.selects.size == 4, 'Short page truncated history')
  assert(store.read('player', after: 3).map { |r| r['__id'] } == [4,5], 'Incremental read')
  table.fail_page = table.selects.size + 2
  rejects('Partial read reported as success') { store.read('player') }
  table.fail_page = nil
  table.lose_ack = true
  values = row(6).reject { |key, _| key == '__id' }
  rejects('Lost acknowledgement hidden') { store.publish(values) }
  assert(store.publish(values)['__id'] == 6 && table.inserts == 1, 'Retry duplicated a confirmed reward')
  rejects('Conflicting reward accepted') { store.publish(values.merge('kind' => 'assist')) }
  puts 'PASS XP boundaries, eligibility, fractions, farming, daily cap, seasons, unlocks, pagination and uncertain writes'
end
