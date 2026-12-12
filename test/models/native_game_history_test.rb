require_relative '../support/billiards'
require_relative '../../lib/game_repository'
require_relative '../../lib/game_simulation'
require_relative '../../games/mancala'
require_relative '../../games/uno'
require_relative '../../games/blackjack'

include GameRoomTest::Assertions
players = %w[Alice Bob]
modes = {GameRoomGames::Mancala => {}, GameRoomGames::Uno => {},
  GameRoomGames::Blackjack => {'starting_chips'=>200, 'round_limit'=>20}}
sources = modes.map do |type, options|
  sim = GameRoomSimulation::Environment.new_game(game: type.new, players: players, options: options, seed: 319)
  25.times do
    break if sim.finished?
    actions = sim.legal_actions
    pick = actions.find { |item| %w[play stand check call].include?(item['action']) } || actions.fetch(0)
    assert_equal(:ok, sim.step(pick))
  end
  [type, sim.session, sim.events]
end
pool = BilliardsFixture::Match.new(players: players, options: {'discipline'=>'friendly','rounds'=>8})
5.times do
  action = pool.game.legal_actions(pool.replay, pool.replay.current_player).fetch(0)
  pool.submit(action['action'], action.reject { |key, _| %w[kind action revision].include?(key) })
end
sources << [GameRoomGames::Billiards, pool.session.merge('__players'=>players), pool.events]

missed = []
sources.each do |type, raw, events|
  session = raw.merge('__id'=>42, 'table_id'=>900, 'player_one'=>players.first)
  repo = GameRepository.new(nil, transport: Object.new)
  rows = events.map { |e| e.merge('__insertion_user'=>e.fetch('actor')) }
  plain = type.new.replay(session, rows, repo)
  assert_equal(rows.size, plain.accepted_events.size)
  assert(rows.size >= 5, "Short fixture: #{type}")
  log = GameRoomSnapshot::EventLog.from_owned(rows[0...-1])
  full = GameRoomSnapshot::EventLog.append_owned(log, rows.last(1))
  game = type.new
  before = game.replay(session, log, repo)
  result = game.replay(session, full, repo)
  assert_equal(plain, result, "Appended projection: #{type}")
  if before.history.is_a?(GameRoomSnapshot::HistoryLog) && result.history.ordered
    assert(result.history.direct_append_of?(before.history), "Recopied all old messages in #{type}")
    assert(game.replay(session, full, repo).history.equal?(result.history), "Unchanged read in #{type}")
  else
    missed << type
  end
  corrected = rows.dup
  corrected[0] = corrected.first.merge('action'=>'not_a_move')
  expected = type.new.replay(session, corrected, repo)
  assert_equal(expected, game.replay(session, GameRoomSnapshot::EventLog.from_owned(corrected), repo),
    "Changed first action of #{type} stayed cached")
end
assert(missed.empty?, "Unindexed native history: #{missed.join(', ')}")
puts 'PASS native histories: append, reread and correction for Mancala, UNO, Blackjack and Billiards'
