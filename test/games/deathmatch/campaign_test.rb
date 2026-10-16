require_relative '../../../lib/deathmatch/campaign'

def assert(value, message); raise message unless value; end
p = GameRoomDeathmatch::Progression
season = {'__id' => 1, 'season' => '2026-summer', 'payload' => JSON.generate(version: 1,
  modes: ['hill'], badges: [{level: 2, title: {en: 'Test veteran', pl: 'Testowy weteran'}}])}
challenge = {'__id' => 1, 'challenge' => 'test-week', 'season' => '2026-summer',
  'payload' => JSON.generate(version: 1, title: {en: 'Diagnostic week'}, kind: 'community_xp',
    target: 12, from: '2026-06-01', until: '2026-06-08', bonus: {from: 1_781_136_000, until: 1_781_222_400, percent: 200})}
rounds = {'__id' => 2, 'challenge' => 'five-hill', 'season' => '2026-summer',
  'payload' => JSON.generate(version: 1, title: {en: 'Diagnostic rounds'}, kind: 'rounds',
    target: 5, mode: 'hill', from: '2026-06-01', until: '2026-06-08')}
campaign = GameRoomDeathmatch::Campaign.new([season, season.merge('__id' => 2)], [challenge, rounds])
assert(campaign.modes('2026-06-01') == ['hill'], 'Wrong seasonal modes')
assert(campaign.modes('2026-09-01') == GameRoomDeathmatch::Campaign::MODES, 'Unconfigured season inherited restrictions')
profile = {season_totals: {'2026-summer' => 50 * p::SCALE, '2026-autumn' => 0}}
assert(campaign.badges(profile, language: 'pl-PL').first == {season: '2026-summer', level: 2, title: 'Testowy weteran'}, 'Old-season badge was lost or translated incorrectly')
assert(campaign.badges(profile, language: 'cs').first[:title] == 'Test veteran', 'Badge lacks language fallback')
assert(campaign.bonus_percent(1_781_136_000, completed: []) == 100, 'Unfinished challenge enabled a bonus')
assert(campaign.bonus_percent(1_781_136_000, completed: ['test-week']) == 200, 'Completed challenge lacks its scheduled bonus')
assert(campaign.bonus_percent(1_781_222_400, completed: ['test-week']) == 100, 'Bonus never ends')
rows = [1,2].map do |id|
  {'__id' => id, 'event_key' => p.event_key('m', id, 'alice', 'kill'), 'account' => 'alice',
    'kind' => 'kill', 'day' => '2026-06-02', 'season' => '2026-summer',
    'payload' => JSON.generate(base: 8 * p::SCALE, private: id == 2, bots: false, humans: 2, victim: 'bob')}
end
rows << rows.last.merge('__id' => 3)
assert(campaign.progress('test-week', rows) == {value: 12 * p::SCALE, target: 12 * p::SCALE, complete: true}, 'Community progress ignores fractions or duplicates')
5.times do |i|
  rows << {'__id' => i + 4, 'event_key' => p.event_key('m', i, 'alice', 'round'), 'account' => 'alice',
    'kind' => 'round', 'day' => '2026-06-02', 'season' => '2026-summer',
    'payload' => JSON.generate(base: 0, private: false, bots: false, humans: 2, mode: 'hill')}
end
assert(campaign.progress('five-hill', rows, account: 'alice')[:complete], 'Completed modes were not counted')
assert(!campaign.progress('five-hill', rows, account: 'bob')[:complete], 'Personal progress leaked to another account')
assert(campaign.progress('test-week', rows)[:value] == 12 * p::SCALE, 'A completed round fabricated XP')
bad = challenge.merge('payload' => JSON.generate(version: 1, kind: 'community_xp'))
begin
  GameRoomDeathmatch::Campaign.new([], [bad])
  raise 'Malformed configuration accepted'
rescue ArgumentError
end
1000.times do |level|
  next if level < 2
  spent = 50 * p::SCALE * level**2
  assert(p.level(spent)[:level] == level && p.level(spent - 1)[:level] == level - 1, 'Main curve threshold drift')
  assert(p.level(spent / 4, seasonal: true)[:level] == level, 'Seasonal curve threshold drift')
end
puts 'PASS campaign definitions, season boundaries, retained badges, modes, private/fractional community progress, duplicates, personal rounds and scheduled bonus boundaries'

class DeathmatchCampaignShortPage
  attr_reader :calls
  def initialize(rows)
    @rows, @calls = rows, 0
  end
  def select(where:, order:, limit:)
    @calls += 1
    @rows.select { |row| row['__id'] > where['__id']['gt'] }.first(1)
  end
end
tables = {
  'deathmatch_seasons' => DeathmatchCampaignShortPage.new([season]),
  'deathmatch_challenges' => DeathmatchCampaignShortPage.new([challenge, rounds])
}
program = Object.new
program.define_singleton_method(:server_table) do |name, app|
  raise 'Production namespace used by test' unless app == 'diagnostic'
  tables.fetch(name)
end
store = GameRoomDeathmatch::CampaignStore.new(program, app_uuid: 'diagnostic')
loaded = store.read
assert(loaded.challenges.keys == ['test-week', 'five-hill'] && tables.values.map(&:calls) == [2,3],
  'A short server page truncated campaign definitions')
tables['deathmatch_challenges'].define_singleton_method(:select) { |**| [challenge] }
begin
  store.read
  raise 'A repeating campaign page was accepted'
rescue IOError => error
  assert(error.message == 'Unordered campaign records', 'Unexpected campaign page failure')
end
puts 'PASS campaign server paging: short pages, complete definitions and non-advancing cursor'
