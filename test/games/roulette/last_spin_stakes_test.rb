require_relative '../../support/dice_games'
require_relative '../../../games/roulette'
include DiceGamesSupport

game = GameRoomGames::Roulette.new
players = %w[Bob Alice]
repo = DiceGamesSupport::Repository.new(players)
random = GameRoomRandom::SeededSource.new(29)
%w[european american french].each do |wheel|
  session = dice_session(game, starting_chips: 100, round_limit: 2, mode: 'casino', wheel: wheel)
  rows = [%w[Bob bet 1|n1|10], %w[Bob ready 1], %w[Alice bet 1|n7|12], %w[Alice ready 1],
    %w[Bob spin 8], %w[Alice ready 2]].each_with_index.map { |(actor,act,value), i| dice_event(i+1,actor,act,value) }
  replay = game.replay(session, rows, repo)
  check(replay.accepted_events == rows && replay.state[:chips] == {'Bob'=>180,'Alice'=>1040}, 'Invalid final spin setup')
  actions = game.legal_actions(replay, 'Bob')
  action = GameRoomBots.choose(game.bot_strategy, actions: actions, game: game, replay: replay, actor: 'Bob', random_source: random)
  check(action['action'] == 'bet' && action['amount'] == 87, 'Bot did not stake the smallest amount that can win on six numbers')
  check(actions.include?(action), 'Selected an unoffered move')
  check(game.surface_action_shortcut(action, replay, 'Bob').default_value == 10, 'Changed the editable suggestion for a human')
  status, plan = game.action_for(action, replay, 'Bob')
  check(status == :ok, 'Best stake was rejected')
  placed = rows + [dice_event(7,'Bob','bet',plan.events.first.value), dice_event(8,'Bob','ready','2')]
  wins = (1..(wheel == 'american' ? 38 : 37)).count do |roll|
    final = game.replay(session, placed + [dice_event(9,'Bob','spin',roll.to_s)], repo)
    check(final.finished? && final.accepted_events.size == 9, 'Spin never settled')
    final.winner == 'Bob'
  end
  check(wins == 6, 'Did not maximize the chance to win the final spin')
  locked = game.replay(session, placed[0...-1], repo)
  second = GameRoomBots.choose(game.bot_strategy, actions: game.legal_actions(locked,'Bob'), game: game,
    replay: locked, actor:'Bob', random_source:random)
  check(second['action'] == 'ready', 'Kept betting after committing the calculated stake')

  # Independent brute-force reference on a small bankroll with competing
  # public wagers and half-chip balances. Directly settle each candidate.
  bets = GameRoomRouletteBets.definitions(wheel).to_h { |b| [b[:key],b] }
  numbers = (0..(wheel == 'american' ? 37 : 36)).to_a
  margins = numbers.map do |number|
    39 - [31 + GameRoomRouletteBets.payout(bets.fetch('red'),12,number,wheel),
          35 + GameRoomRouletteBets.payout(bets.fetch('n7'),8,number,wheel)].max
  end
  plan = GameRoomGames::RouletteFinalSpin.new(wheel, margins)
  %w[n7 black l0 z0 dozen1].each do |key|
    bet = bets.fetch(key)
    grades = (1..19).to_h do |amount|
      wins = ties = 0
      numbers.each do |number|
        balance = margins[number] - 2*amount + GameRoomRouletteBets.payout(bet,2*amount,number,wheel)
        wins += 1 if balance > 0
        ties += 1 if balance.zero?
      end
      [amount,2*wins+ties]
    end
    expected = grades.key(grades.values.max)
    check(plan.best_amount(bet,19) == expected && plan.score(bet,expected) == grades.fetch(expected), 'Thresholds diverged from all legal stakes')
  end
  operations = 0
  meter = TracePoint.new(:call) { |event| operations += 1 if event.method_id == :payout && event.self.equal?(GameRoomRouletteBets) }
  meter.enable { plan.best_amount(bets.fetch('black'),1_000_000_000) }
  check(operations == numbers.size, 'Work depended on the size of the bankroll')
end
puts 'PASS final casino bets: 3 wheels, all actual payouts, lawful minimal stake, unchanged human amount'
