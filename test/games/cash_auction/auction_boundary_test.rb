require_relative '../../support/cash_auction'

include GameRoomTest::Assertions
f = CashAuctionFixture::Match.new(rules_version: 2, options: {'content_language_id'=>'en'})
f.begin_round
f.bid('Bob', 100)
old = f.replay
deadline = old.state[:auction_deadline]
interval = old.state[:options]['count_interval']
f.now = deadline - interval
calls = f.game.timer_announcements(old, 'Alice', now: f.now)
assert(calls.one? && calls.first[1].include?('three times'), 'The third call is not made while bidding is open')
assert_equal(:auction, f.replay.state[:phase])
assert_equal(nil, f.game.automatic_action(old, 'Alice', context: f.context))
f.now += 1
f.bid('Alice', 125)
assert_equal(0, f.replay.state[:leader], 'A bid after the third call was lost')
assert_equal(f.now + 4 * interval, f.replay.state[:auction_deadline])
assert_equal([], f.game.timer_announcements(f.replay, 'Alice', now: f.now))
f.now = deadline
before = f.replay
f.append_raw(action: 'auction_closed', value: [before.state[:round], old.state[:bid_revision], deadline].join('|'))
assert_equal(before, f.replay, 'A close prepared for the previous bidder overruled a valid raise')
withdraw = {'kind'=>'question', 'action'=>'pass', 'question_id'=>f.game.surface_spec(f.replay, 'Bob').id}
assert_equal(:invalid, f.plan(withdraw, actor: 'Bob').first, 'Removed withdrawal was still accepted')
assert_equal(before, f.replay, 'Refused withdrawal changed the auction')
assert_equal(:ok, f.plan(f.bid_selection('Bob', 150), actor: 'Bob').first, 'Bob lost the right to raise')
f.close_auction
assert_equal(nil, f.game.round_timing_event_ids(f.replay, repository: f.repository).last,
  'The clock stopped before the buyer could answer the question')
assert_equal('Alice', f.replay.players[f.replay.state[:leader]])
assert(f.replay.history.last.text.start_with?('Sold to Alice'), 'Closing repeated the third call')
f.reveal_question
state = f.replay.state
id = f.game.surface_spec(f.replay, 'Alice').id
selection = {'kind'=>'question', 'action'=>'hint', 'question_id'=>id}
price = (state[:cash][0] + 9) / 10
assert_equal(:invalid, f.plan(selection, actor: 'Bob').first)
cash, pot = state[:cash].dup, state[:pot]
f.submit(selection)
assert_equal(cash[0] - price, f.replay.state[:cash][0])
assert_equal(pot, f.replay.state[:pot], 'Hint payment was awarded back as part of the pool')
assert_equal(:invalid, f.plan(selection).first, 'A hint could be bought twice')
surface = f.game.surface_spec(f.replay, 'Alice')
assert_equal(2, surface.options.length)
assert(surface.options.any? { |option| option.id == state[:question][:correct_index].to_s })
assert_equal([], surface.extra_commands)
f.answer_correct('Alice')
assert(f.replay.history.last.text.include?(state[:question][:choices][state[:question][:correct_index]]), 'A correct answer was not named')
assert_equal(f.replay, GameRoomGames::CashAuction.new.replay(f.session, f.events, f.repository))
[:no_bid, :chest, :chest_all_in].each do |outcome|
  round = CashAuctionFixture::Match.new(rules_version: GameRoomCashAuction::Rules::CURRENT_VERSION)
  round.begin_round(chest: outcome != :no_bid)
  if outcome == :chest_all_in
    round.submit(round.bid_selection('Alice', 'A'), actor: 'Alice')
  else
    round.bid('Alice', 200) if outcome == :chest
    round.close_auction
  end
  timing = -> { round.game.round_timing_event_ids(round.replay, repository: round.repository) }
  assert_equal(round.events.last['id'], timing.call.last, "The clock continued after #{outcome}")
  round.now = round.replay.state[:resume_at]
  round.automatic
  assert_equal([round.events.last['id'], nil], timing.call, 'The next wheel did not restart the round clock')
end
puts 'PASS auction third-call grace, raising/reset and stale close; withdrawal, authenticated paid hint, stable answers and correct-answer feedback'
