require_relative '../../support/deathmatch_lms'
require_relative '../../../lib/deathmatch/bot'

policy = GameRoomDeathmatch::Hill
Player = Struct.new(:x, :y, :health)
players = [Player.new(15, 15, 100), Player.new(30, 30, 100)]
hill = policy.new([0, 0])
59.times { hill.step(0.017, players, [true, true]) }
assert(hill.scores == [1, 0], 'Small frame fractions lost the zone point')
players[1].x = players[1].y = 20
100.times { hill.step(0.1, players, [true, true]) }
assert(hill.scores == [1, 0], 'Contested zone awarded points')
players[0].health = 0
10.times { hill.step(0.1, players, [true, true]) }
assert(hill.scores == [1, 1], 'Dead players still contest the zone')
hill.step(1, players, [true, false])
assert(hill.scores == [1, 1], 'Departed player captured a zone')
players[1].x = 24.5
assert(!policy.inside?(players[1]), 'Zone exceeds its ten-cell boundary')

$game_room_test_user = 'Alice'
h = DeathmatchLMSTest::Harness.new(options: {'mode' => 'hill'})
begin
  assert(h.replay.state[:options]['map'] == policy::MAP_ID, 'Hill uses an unsupported map')
  definitions = h.game.effective_option_definitions('mode' => 'hill')
  assert(definitions.find { |entry| entry.key == 'map' }.choices.map(&:value) == [policy::MAP_ID], 'Hill offers arbitrary maps')
  e = h.clients['Alice'].engine
  e.players[0].x = e.players[0].y = 20
  e.players[1].x = e.players[1].y = 32
  h.advance(40, seconds: 0.1)
  assert(h.replay.state[:hill_scores][0] >= 3, 'Native runner did not persist zone points')
  h.assert_agreement
  # A point already queued before the opponent enters may still commit.
  score = e.hill.scores[0]
  e.players[1].x = e.players[1].y = 21
  h.advance(20, seconds: 0.1)
  assert(h.replay.state[:hill_scores][0] == score, 'Both people earn zone points while contested')
  h.transfer_to('Bob')
  e = h.clients['Bob'].engine
  assert(e.hill.scores == h.replay.state[:hill_scores], 'Host transfer lost accepted zone points')
  stale = h.game.hill_value(h.replay, [score + 1, 0])
  h.leave('Alice')
  assert(!h.game.send(:hill_valid?, h.replay.state, h.replay.players, stale), 'Old roster reused a zone proposal')
  h.close
ensure
  h.close
end

h = DeathmatchLMSTest::Harness.new(options: {'mode' => 'hill'})
begin
  e = h.clients['Alice'].engine
  e.players[0].x = e.players[0].y = 20
  e.players[1].x = e.players[1].y = 35
  h.until_state('Zone match never reached its winning point', count: 1350, seconds: 0.1) { h.replay.finished? }
  assert(h.replay.winner == 'Alice' && h.replay.state[:hill_scores] == [120, 0], 'Wrong winner or score overflow')
  h.assert_agreement
  assert(h.game.participant_scores(h.replay)['Alice'] == 120, 'Score summary uses kills instead of zone points')
  assert(h.game.surface_spec(h.replay, 'Alice').hill_scores == [120, 0], 'Surface lost zone points')
ensure
  h.close
end

map = GameRoomDeathmatch::Maps.fetch(policy::MAP_ID)
assert(map.spawns.uniq.length == 8 && map.spawns.all? { |x, y| map.walkable?(x, y) }, 'Map has invalid spawns')
(15..24).each { |x| (15..24).each { |y| assert(map.walkable?(x, y), 'Zone is not walkable') } }
e = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
e.hill = policy.new([0, 0])
e.players[0].x, e.players[0].y, e.players[0].angle = 12, 19.5, 90
e.players[1].health = 0
bot = GameRoomDeathmatch::Bot.new(0)
100.times { e.step(0.1, inputs: {0 => bot.input(e, 0.1)}) }
assert(policy.inside?(e.players[0]), 'Bot does not head for the objective')
puts 'PASS King of the Hill: continuous/contested control, geometry, native scoring, host transfer, stale roster, full 120-point match and objective bot'

require_relative '../../support/deathmatch_rules'
game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: DeathmatchRulesTest::Transport.new)
session = DeathmatchRulesTest.session(options: {'mode' => 'hill'})
replay = game.replay(session, [], repository)
events = []
[[9, 0], [10, 0], [19, 0], [20, 0]].each do |scores|
  value = game.hill_value(replay, scores, day: '2026-10-09', private_table: true)
  assert(value && value.bytesize <= 64, 'Zone XP receipt exceeds the LiveSessions record')
  events << DeathmatchRulesTest.event('dm_hill', value, id: events.length + 1)
  replay = game.replay(session, events, repository)
end
rows = replay.state[:rewards]
assert(rows.length == 2 && rows.all? { |row| row['kind'] == 'objective' }, 'Ten seconds did not create exactly one XP reward')
ledger = GameRoomDeathmatch::ProgressionLedger.new(rows.each_with_index.map { |row, i| row.merge('__id' => i + 1) })
assert(ledger.total == GameRoomDeathmatch::Progression::SCALE, 'Two private zone rewards should grant one XP')
assert(!game.hill_value(replay, [21, 0], day: '2026-02-31'), 'Invalid zone reward date accepted')
assert(game.normalize_options('mode' => 'hill', 'map' => 'rtr_squaremap')['map'] == policy::MAP_ID, 'A removed map bypasses the hill map restriction')
puts 'PASS ten-second objective XP, private reduction, bounded receipt and invalid dates'
