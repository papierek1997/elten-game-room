require_relative '../../support/duck_game_adapter'

include DuckGameAdapterTest
include GameRoomTest::Assertions

game = GameRoomGames::DuckRacing.new
players = %w[Alice Bob Carol Dave Eve Frank Grace Heidi]
solo = game.default_options
opts = solo.merge('pairs' => true)
assert_equal(false, solo.fetch('pairs'))
assert_equal([4, 6, 8], game.tournament_capabilities(options: opts).fetch(:player_counts))
assert_equal((2..8).to_a, game.tournament_capabilities(options: solo).fetch(:player_counts))
assert_equal(nil, game.validation_error(opts))
assert(game.options_summary(opts).include?('Play in pairs'))

[4, 6, 8].each do |count|
  names = players.take(count)
  ids = Array.new(count) { |i| i / 2 }.reverse
  options = game.with_team_assignment(opts, players: names, seats: ids)
  h = Harness.new(count: count, kind: 'dice_duel', options: options)
  replay = h.start
  race = replay.state[:race]
  expected = (0...count).step(2).to_a.reverse + (1...count).step(2).to_a.reverse
  assert_equal(expected, race[:pairs].order)
  assert_equal(names.fetch(expected.first), replay.current_player)
  visited = []
  runner = LOGIC::Race.new(race = LOGIC::Session.copy(race))
  count.times do
    seat = race[:turn]
    visited << seat
    race[:racers][seat][:skip_turns] = 1
    assert(runner.apply(seat: seat, revision: race[:revision], action: {kind: :skip}))
  end
  assert_equal(expected, visited)
  assert_equal(expected.first, race[:turn])
end
missing = Harness.new(count: 4, kind: 'dice_duel', options: opts)
assert_equal(:invalid, missing.plan({'action' => 'start'}).first)

names = players.take(4)
options = game.with_team_assignment(opts, players: names, seats: [0, 0, 1, 1])
h = Harness.new(count: 4, options: options, kind: 'dice_duel')
start = h.start
setup = lambda do |positions|
  replay = LOGIC::Session.copy(start)
  race = replay.state[:race]
  race[:occupants] = {}
  positions.each_with_index do |progress, seat|
    race[:racers][seat][:progress] = progress
    LOGIC::Board.arrive!(race[:occupants], seat, LOGIC::Board.square(progress))
  end
  [replay, race, LOGIC::Race.new(race)]
end
card = lambda do |race, kind, seat = 0|
  copy = LOGIC::Cards::Copy.new("duck-card-#{race[:next_card]}", kind)
  race[:next_card] += 1
  race[:racers][seat][:hand] << copy
  copy.id
end
play = lambda do |race, runner, kind, target = nil|
  runner.apply(seat: race[:turn], revision: race[:revision],
    action: {kind: :play, card: card.call(race, kind, race[:turn]), target: target})
end

# Five of six full laps; the partner is on square 28. No extra roll or landing bonus.
replay, race, runner = setup.call([120, 57, 57, 115])
assert_equal(5, race[:pairs].completed(0, race[:racers]))
assert(game.standings_text(replay).start_with?("Alice and Bob: 5 of 6 laps.\nAlice: completed laps: 4"))
helix = card.call(race, 'helix')
rival_card = card.call(race, 'guided_missile')
actions = game.legal_actions(replay, 'Alice')
targets = ->(id) { actions.filter_map { |action| action['input']['target'] if action['input']['card'] == id } }
assert_equal([2, 3], targets.call(rival_card))
assert_equal([0, 1, 2, 3], targets.call(helix))
assert(!runner.apply(seat: 0, revision: 0, action: {kind: :play, card: rival_card, target: 1}))
view = game.bot_observation(replay, 'Alice')
assert(view[:racers].values.none? { |racer| racer.key?(:hand) })
assert(view[:hand].none? { |copy| race[:racers][1][:hand].any? { |other| other.id == copy[:id] } })
best = game.bot_strategy.choose(actions: actions, observation: view, actor: 'Alice', game: game, replay: replay, context: nil)
assert_equal([helix, 1], best.fetch('input').values_at('card', 'target'))
assert(runner.apply(seat: 0, revision: 0, action: {kind: :play, card: helix, target: 1}))
assert_equal([:finished, 1, false, []], race.values_at(:phase, :winner, :rolled, :pending))
assert_equal(6, race[:pairs].completed(0, race[:racers]))
final = game.send(:replay_from_state, replay.state, h.session, [], [])
assert_equal('team:0', final.winner)
assert_equal('Alice and Bob win the race.', game.result_text(final))
result = game.tournament_result(final, options: options)
assert_equal(['team:0'], result[:winners])
assert_equal(names.take(2), result[:units]['team:0'])
assert_equal({'team:0' => 6, 'team:1' => 4}, result[:scores])

_, race, runner = setup.call([90, 57, 2, 8])
assert(play.call(race, runner, 'helix', 1))
assert_equal([[:final_lap, [0, 1]]], race[:notices].select { |notice| notice.first == :final_lap })
_, race, runner = setup.call([90, 61, 2, 8])
assert(play.call(race, runner, 'withdrawal', 1))
assert_equal(4, race[:pairs].completed(0, race[:racers]))
assert(!race[:notices].any? { |notice| notice.first == :final_lap })

# On square 3 all four unfrozen occupants play, including the last arriving ally. Ignore the allied oil trap too.
_, race, runner = setup.call([0, 2, 2, 2])
race[:occupants][3] = [2, 3, 1]
race[:traps][3] = {owner: 1, card: LOGIC::Cards::Copy.new('trap', 'oil_stain')}
assert(play.call(race, runner, 'impulsion', 0))
assert_equal([2, 3, 1, 0], race[:challenge][:participants])
assert(race[:traps].key?(3))
_, race, runner = setup.call([15, 17, 7, 9])
race[:traps][18] = {owner: 1, card: LOGIC::Cards::Copy.new('trap', 'mine')}
assert(play.call(race, runner, 'impulsion', 0))
assert(!race[:traps].key?(18))
assert_equal(2, race[:racers][0][:progress])
_, race, runner = setup.call([0, 2, 5, 6])
assert(play.call(race, runner, 'impulsion', 0))
assert_equal(nil, race[:challenge])

_, race, runner = setup.call([0, 4, 7, 10])
hands = race[:racers].transform_values { |r| r[:hand].map(&:id) }
assert(play.call(race, runner, 'hand_mix'))
assert_equal([hands[3], hands[2], hands[0], hands[1]], race[:racers].values.map { |r| r[:hand].map(&:id) })
%w[super_challenge curiosity].each do |kind|
  _, race, runner = setup.call([0, 4, 7, 10])
  [2, 3].each { |seat| race[:racers][seat][:frozen_turns] = 1 }
  assert_equal(kind == 'curiosity', play.call(race, runner, kind))
  assert_equal(kind == 'curiosity' ? [0, 1, 2, 3] : nil, race.dig(:challenge, :participants))
end

# A frozen opponent cannot take part. Don't consume either the card or
# the one play per turn when a solo race has no other eligible player.
individual = Harness.new(kind: 'dice_duel')
table = LOGIC::Session.copy(individual.start)
race = table.state[:race]
copy = card.call(race, 'super_challenge')
race[:racers][1][:frozen_turns] = 2
selection = {'action'=>'race', 'input'=>{'kind'=>'play', 'card'=>copy}}
assert(!individual.game.legal_actions(table, 'Alice').any? { |a| a.dig('input', 'card') == copy })
assert_equal(:invalid, individual.plan(selection, snapshot: table).first)
assert(!LOGIC::Race.new(race).apply(seat: 0, revision: race[:revision], action: {kind: :play, card: copy}))
assert(!race[:card_played] && race[:racers][0][:hand].any? { |c| c.id == copy })
# Keep already recorded moves reproducible, including their card removal.
archived = LOGIC::Session.copy(table.state)
assert(LOGIC::Session.apply(archived, selection.merge('revision'=>archived[:revision]),
  seat: 0, moderator: true, now_ms: individual.now_ms, replaying: true))
assert(archived[:race][:card_played] && !archived[:round])
race[:racers][1][:frozen_turns] = 0
assert_equal(:ok, individual.plan(selection, snapshot: table).first)

teams = [0, 0, 1, 1]
balances = {0 => 10, 1 => 10, 2 => 10, 3 => 1}
settle = ->(values) { LOGIC::ChallengeEngine.settlement('dice_duel', balances: balances,
  results: values.each_with_index.to_h { |score, seat| [seat, {score: score}] }, teams: teams) }
shared = settle.call([6, 6, 3, 1])
assert_equal([0, 1], shared.winner)
assert_equal({0 => 12, 1 => 12, 2 => 7, 3 => 0}, shared.balances)
assert_equal('Alice and Bob win the challenge.', game.send(:settlement_outcome_text, shared, names))
assert_equal({0 => 11, 1 => 9, 2 => 11, 3 => 0}, settle.call([6, 5, 6, 3]).balances)
assert_equal({0 => 14, 1 => 10, 2 => 7, 3 => 0}, settle.call([6, 1, 3, 1]).balances)
quiz = LOGIC::ChallengeEngine.settlement('quiz', balances: balances,
  results: [true, true, true, false].each_with_index.to_h { |ok, i| [i, {correct: ok}] }, teams: teams)
assert_equal({0 => 4, 1 => 4, 2 => 4}, quiz.grants)
puts 'PASS Duck Racing pairs: roster, turns, team finish, cards, traps, challenges, bot, standings and tournament result'
