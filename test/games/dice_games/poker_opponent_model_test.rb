require_relative '../../support/dice_games'
include DiceGamesSupport

strategy = GameRoomDicePokerStrategy
%w[classic no_straights aces_high].each do |variant|
  single = strategy.random_outcomes(variant)
  [2, 3].each do |attempts|
    distribution = strategy.modeled_outcomes(variant, attempts)
    check((distribution.values.sum(&:last) - 1).abs < 1e-10, 'Opponent probability mass was lost')
    check(distribution.keys == single.keys, 'Opponent model dropped possible own hands')
    last = 0.0
    distribution.each_value do |lower, equal|
      check((lower - last).abs < 1e-10 && equal >= 0, 'Invalid cumulative opponent distribution')
      last += equal
    end
    percentile = distribution.sum { |rank, (_, equal)| lower, tie = single.fetch(rank); equal * (lower + tie / 2) }
    check(percentile > 0.6, 'Retaining dice has no advantage over a single full throw')
  end
end
check(strategy.modeled_outcomes('classic', 3).equal?(strategy.modeled_outcomes('classic', 3)), 'Model is rebuilt per action')
# A stopped opening hand caps the opponents' rolls, but only in this variant.
game = GameRoomGames::DicePoker.new
repo = DiceGamesSupport::Repository.new(%w[Alice Bob])
decision = lambda do |limited, throws, rolls|
  session = dice_session(game, opener_limit: limited, throws: throws, starting_chips: 10, stake: 10)
  events = [dice_event(1, 'Alice', 'ante', '1')]
  rolls.each { |dice| events << dice_event(events.size + 1, 'Alice', 'roll', dice) }
  replay = game.replay(session, events, repo)
  check(replay.accepted_events == events, 'Invalid opening-hand fixture')
  game.legal_actions(replay, 'Alice').max_by { |action| game.bot_action_score(replay, 'Alice', action) }
end
[2, 3].each do |throws|
  strong = ['1,6,6,6,6']
  check(decision.call(false, throws, strong)['action'] == 'roll', 'Unrestricted opener missed a free improvement')
  check(decision.call(true, throws, strong)['action'] == 'score', 'Gave an extra roll to the opponent with four sixes')
  check(decision.call(true, throws, ['1,1,2,3,6'])['action'] == 'roll', 'Opener always stops even with a weak hand')
  check(decision.call(false, throws, strong)['action'] == 'roll', 'Opener limit leaked through the plan cache')
end
puts 'PASS bounded retained-dice opponent distributions, all variants and cache reuse'
