require_relative '../../support/cash_auction'
include GameRoomTest::Assertions
rules = GameRoomCashAuction::Rules
auction = lambda do |ante, starting = 10_000|
  f = CashAuctionFixture::Match.new(players: %w[Alice Bob], rules_version: rules::CURRENT_VERSION,
    options: {'ante'=>ante, 'starting_points'=>starting, 'content_language_id'=>'en'})
  f.begin_round
  f
end

[[100, 100, 125], [100, 200, 225], [100, 250, 275], [100, 251, 277],
 [100, 500, 550], [100, 501, 552], [101, 105, 131], [1, 1, 2],
 [100, 2500, 2750], [100, 5000, 5500]].each do |ante, highest, minimum|
  f = auction.call(ante)
  f.bid('Bob', highest)
  view = f.replay
  assert_equal(minimum.to_s, f.game.surface_spec(view, 'Alice').value)
  low = f.bid_selection('Alice', minimum - 1)
  assert_equal([:invalid_bet, nil], f.plan(low))
  [:invalid_bet, :stale_view].each do |status|
    view.state[:auction_deadline] = Time.now.to_i + 60
    assert_equal("Minimum bid: #{minimum}.", f.game.move_error_for(status, selection: low, replay: view, actor: 'Alice'))
  end
  f.game.legal_actions(view, 'Alice', context: f.context).each do |move|
    assert(move['answer'] == 'A' || move['answer'].to_i >= minimum)
    assert_equal(:ok, f.plan(move).first)
  end
  f.bid('Alice', minimum)
  assert_equal(minimum, f.replay.state[:highest])
end

%w[A 525].each do |answer|
  f = auction.call(100, 625)
  f.bid('Alice', 100)
  f.bid('Bob', 500)
  before = f.replay
  assert_equal('525', f.game.surface_spec(before, 'Alice').value)
  assert_equal(:invalid_bet, f.plan(f.bid_selection('Alice', 524)).first)
  f.append_raw(action: 'bid', value: '1|525')
  assert_equal(before, f.replay, 'A partial raise must use the terminal all-in action')
  f.bid('Alice', answer)
  assert_equal([:question_pending, 525, 0], f.replay.state.values_at(:phase, :highest, :leader))
  assert_equal(0, f.replay.state[:cash].first)
  assert_equal(1225, f.replay.state[:pot], 'Earlier contribution charged twice')
end

# The representative raise is too expensive. The new legal floor either
# fits the budget or makes the bot wait; it cannot fall back to highest + 1.
[[1100, '1210'], [1125, nil]].each do |highest, expected|
  f = auction.call(300, 10_100)
  f.bid('Alice', highest)
  view = f.replay
  choice = f.game.bot_strategy.choose(actions: f.game.legal_actions(view, 'Bob', context: f.context),
    actor: 'Bob', random_source: nil, game: f.game, replay: view, context: f.context)
  assert_equal(expected, choice&.fetch('answer'))
end
puts 'PASS Cash Auction: rounded minimums, bot budget, prior contributions and all-in exception'
