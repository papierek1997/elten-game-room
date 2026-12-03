require_relative '../../support/assertions'
require_relative '../../support/elten_array_shuffle'
require_relative '../../../games/spades'
require_relative '../../../lib/game_simulation'

include GameRoomTest::Assertions

game = GameRoomGames::Spades.new
players = %w[Anna Bartek Celina Dawid]
repository = GameRoomSimulation::Repository.new(players)
options = game.with_team_assignment({'team_size' => 2}, players: players, seats: [0, 0, 1, 1])
session = {'options' => JSON.generate(game.game_start_options(options, players: players))}
seed = '000102030405060708090a0b0c0d0e0f'
records = []
append = lambda do |actor, action, value|
  records << {'id' => records.size + 1, 'actor' => actor, 'action' => action, 'value' => value.to_s}
  game.replay(session, records, repository)
end
read_v = lambda do |view, viewer = 'Observer'|
  game.game_shortcuts(view, viewer).find { |key| key.key == 'v' && key.modifiers.to_a.empty? }.message.lines.map(&:chomp)
end

view = append.call('Anna', 'deal', "1|0|#{seed}")
assert_equal(['Team Anna and Bartek: no bid yet.', 'Team Celina and Dawid: no bid yet.',
              'Total: 0 of 13.'], read_v.call(view))
view = append.call('Celina', 'bid', 3)
assert_equal(['Team Anna and Bartek: no bid yet.', 'Team Celina and Dawid: 0 of 3.',
              'Total: 0 of 13.'], read_v.call(view, 'Anna'))
GameRoomLocalization.boot(host_language: 'pl')
assert_equal(['Drużyna Anna i Bartek: brak deklaracji.', 'Drużyna Celina i Dawid: 0 z 3.',
              'Wszystkich: 0 z 13.'], read_v.call(view))
GameRoomLocalization.boot(host_language: 'en')
view = append.call('Bartek', 'bid', 0)
assert_equal('Team Anna and Bartek: 0 of 0.', read_v.call(view).first, 'A nil bid is not an absent bid')
view = append.call('Dawid', 'bid', 4)
assert_equal('Team Celina and Dawid: 0 of 7.', read_v.call(view)[1])
view = append.call('Anna', 'bid', 2)
assert_equal(read_v.call(view, 'Bartek'), read_v.call(view), 'An observer should hear the same summary')

13.times do |completed|
  players.size.times do |card_index|
    actor = view.current_player
    card = game.legal_actions(view, actor).first.fetch('card')
    view = append.call(actor, 'play', card)
    expected = card_index == players.size - 1 ? completed + 1 : completed
    assert_equal("Total: #{expected} of 13.", read_v.call(view).last)
  end
end
assert_equal(:round_complete, view.state[:phase])
view = append.call('Anna', 'deal', "2|1|#{seed}")
assert_equal(['Team Anna and Bartek: no bid yet.', 'Team Celina and Dawid: no bid yet.',
              'Total: 0 of 13.'], read_v.call(view))

{3 => 17, 5 => 10, 6 => 8}.each do |count, total|
  roster = %w[A B C D E F].first(count)
  repo = GameRoomSimulation::Repository.new(roster)
  events = [{'id' => 1, 'actor' => 'A', 'action' => 'deal', 'value' => "1|0|#{seed}"},
            {'id' => 2, 'actor' => 'B', 'action' => 'bid', 'value' => '3'}]
  view = game.replay({'options' => '{}'}, events, repo)
  expected = roster.map { |name| name == 'B' ? 'B: 0 of 3.' : "#{name}: no bid yet." }
  assert_equal(expected + ["Total: 0 of #{total}."], read_v.call(view))
end

puts 'PASS Spades V: partial team and individual bids, completed tricks only, full hand and next deal'
