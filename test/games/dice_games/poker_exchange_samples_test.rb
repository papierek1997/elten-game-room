require_relative '../../../games/poker'
require_relative '../../support/private_simulation'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

class CompleteHandPoker < GameRoomGames::Poker
  attr_reader :ranked_samples, :observed_draws

  def poker_model_exchange_count(hand, count, preferred)
    super.tap { @observed = [count, hand.dup] }
  end

  def five_card_rank(cards)
    raise "Exchange planner ranked #{cards.length} cards instead of five" unless cards.length == 5
    raise 'A sampled hand contained a card twice' unless cards.uniq.size == cards.size
    if @observed
      count, old = @observed
      (@observed_draws ||= []) << [count, (cards - old).size]
      @observed = nil
    end
    @ranked_samples = @ranked_samples.to_i + 1
    super
  end
end

[['nine', false, 4], ['full', false, 4], ['nine', true, 3]].each do |deck, draw_five, count|
  game = CompleteHandPoker.new
  env = GameRoomTest::PrivateSimulation.new_game(game: game, players: %w[Alice Bob Carol Dave].first(count),
    options: {'deck'=>deck, 'variant'=>'draw', 'draw_five'=>draw_five, 'blind_interval'=>'never'}, seed: 992)
  count.times do
    break if env.replay.state[:phase] == :exchange
    selection = env.legal_actions.find { |item| %w[call check].include?(item['action']) }
    assert(selection, 'No ordinary opening call/check')
    assert_equal(:ok, env.step(selection))
  end
  assert_equal(:exchange, env.replay.state[:phase])
  actor = env.active_actor
  before = Marshal.dump(env.replay)
  actions = env.legal_actions
  scores = actions.map { |action| game.bot_action_score(env.replay, actor, action) }
  assert(scores.all? { |score| score.is_a?(Numeric) && score.finite? })
  assert(game.ranked_samples.to_i >= 96 * (count - 1), 'The real opponent sampler was not exercised')
  assert_equal(before, Marshal.dump(env.replay), 'Planning mutated the accepted deal')
  selected = GameRoomBots.choose(game.bot_strategy, actions: actions, actor: actor,
    random_source: GameRoomRandom::SeededSource.new(17), game: game, replay: env.replay)
  assert(actions.include?(selected), 'The real bot strategy did not choose a legal exchange')
  assert_equal(:ok, env.step(selected, actor: actor))
  assert(env.replay.state[:hands].values.all? { |hand| hand.length == 5 }, 'Exchange changed an actual hand size')
  assert_equal(env.replay, game.replay(env.session, env.events, env.repository))
end

# The fourth player sees three publicly announced three-card draws. Four
# undealt cards have to serve everyone by recycling the EARLIER discards.
%w[nine full].each do |deck|
  game = CompleteHandPoker.new
  sim = GameRoomTest::PrivateSimulation.new_game(game: game, players: %w[A B C D], seed: 24,
    options: {'deck'=>deck, 'variant'=>'draw', 'jacks_or_better'=>false, 'draw_five'=>false})
  4.times do
    break if sim.replay.state[:phase] == :exchange
    assert_equal(:ok, sim.step(sim.legal_actions.find { |a| %w[call check].include?(a['action']) }))
  end
  3.times do
    p = sim.active_actor
    hand = sim.replay.state[:hands].fetch(p).dup
    exchange = sim.legal_actions.find { |a| JSON.parse(a.fetch('cards')).size == 3 }
    assert_equal(:ok, sim.step(exchange))
    assert_equal(3, (sim.replay.state[:hands].fetch(p) - hand).size)
  end
  assert_equal([3,3,3], game.send(:poker_public_exchanges, sim.replay).values)
  game.bot_action_score(sim.replay, sim.active_actor, sim.legal_actions.first)
  assert_equal({[3,3] => 288}, game.observed_draws.tally, 'A publicly exchanged card was left in a simulated rival hand')
end

# If we occupy an earlier seat, our discards can reach a LATER player
# only after their stock is exhausted. No player receives their own discard.
game = CompleteHandPoker.new
world = {stock: %w[AS 9H], muck: %w[TS], seed: 14,
  later: [[%w[AD AC], %w[KS KH KD]], [%w[JS JH], %w[QC QD QH]]]}
draw, fixed, symbolic = game.send(:poker_exchange_continuation, world, 2)
assert_equal(%w[AS 9H], draw)
assert_equal([game.send(:five_card_rank, %w[JS JH KS KH KD])], fixed)
assert_equal([[0,1,'AC','AD','TS'].map(&:to_s).sort], symbolic.map { |h| h.map(&:to_s).sort })
assert_equal(%w[AS 9H], world[:stock])
assert_equal(%w[TS], world[:muck])

# A bot sees the count, never the identity of a discarded card. It must
# neither walk previous deals nor retain counts from a mutable replacement.
events = [Object.new, {'action'=>'deal'}, {'action'=>'exchange','actor'=>'A','value'=>'AS,KH'}]
replay = Struct.new(:state, :accepted_events).new({options: {}}, events)
assert_equal({'A'=>2}, game.send(:poker_public_exchanges, replay))
events.last['value'] = '8S,4H'
assert_equal({'A'=>2}, game.send(:poker_public_exchanges, replay))
events.last['value'] = '7D,8D,QS'
assert_equal({'A'=>3}, game.send(:poker_public_exchanges, replay))
sealed = GameRoomSnapshot::EventLog.from_owned([{'action'=>'deal'}, {'action'=>'exchange','actor'=>'B','value'=>'~1:2'}])
GameRoomParticipantDecisionEvents.attach(replay, sealed)
replay.state[:options]['thinking_time'] = 5
assert_equal({'B'=>0}, game.send(:poker_public_exchanges, replay))
assert(game.send(:poker_public_exchanges, replay).equal?(game.send(:poker_public_exchanges, replay)))
replay.state[:options].clear
assert_equal({'B'=>1}, game.send(:poker_public_exchanges, replay), 'Only a timed game strips the clock envelope')
puts 'PASS Poker exchange samples: legal full/short draws, complete observed exchanges, ordered recycling, finite scores and unchanged replay'
