require_relative '../../support/duck_challenge_native'
require_relative '../../support/cash_auction'
require_relative '../../../lib/quiz_reports'
include GameRoomTest::Assertions
rules = GameRoomCashAuction::Rules
make = -> { CashAuctionFixture::Match.new(players: %w[Alice Bob], rules_version: rules::CURRENT_VERSION,
  options: {'content_language_id'=>'en', 'starting_points'=>1000, 'ante'=>100}) }
f = make.call
t = GameRoomQuizReports::Tracker.new(user: 'Bob', current_user: -> { 'Bob' })
assert_equal(nil, f.game.reportable_question(f.replay))
2.times do |i|
  f.begin_round
  f.bid('Alice', 100)
  f.close_auction
  assert_equal(nil, f.game.reportable_question(f.replay))
  f.reveal_question(seed: i + 1)
  report = f.game.reportable_question(f.replay)
  assert_equal(f.replay.state[:category_label], report.fetch('category'))
  assert_equal(f.replay.state[:question][:correct_index], report.fetch('answers').index(report.fetch('correct')))
  2.times { t.observe('table', report) }
  f.answer_correct('Alice')
  assert_equal(nil, f.game.reportable_question(f.replay))
end
assert_equal('Question marked.', t.mark('previous'))
assert_equal('Question marked.', t.mark('current'))
assert_equal(2, t.questions.map { |q| q['id'] }.uniq.size)
assert_equal('This question is already marked.', t.mark('current'))

[true, false].each do |correct|
  f = make.call
  f.begin_round
  f.bid('Alice', 'A')
  assert_equal(:question_pending, f.replay.state[:phase])
  assert_equal(false, f.replay.state[:eliminated][0])
  f.reveal_question
  answer = f.replay.state[:question][:correct_index]
  f.answer('Alice', correct ? answer : (answer + 1) % 4)
  assert_equal(!correct, f.replay.state[:eliminated][0])
  assert_equal(correct ? :drawing : :finished, f.replay.state[:phase])
  assert_equal('Bob', f.replay.winner) unless correct
end
f = make.call
f.begin_round
f.bid('Bob', 850)
f.bid('Alice', 851)
f.close_auction
f.reveal_question
f.answer_correct('Alice')
assert_equal([false, true], f.replay.state[:eliminated], 'A player with less than the next ante got an extra auction')
assert_equal(1, f.replay.state[:round])
assert_equal(:finished, f.replay.state[:phase])

f = make.call
f.begin_round
view = f.replay
state = view.state
choose = ->(actor) { f.game.bot_strategy.choose(actions: f.game.legal_actions(view, actor, context: f.context),
  actor: actor, game: f.game, replay: view, context: f.context, random_source: nil) }
state[:cash] = [900, 500]
state[:highest] = 270
state[:leader] = 0
state[:contributions] = [270, 0]
state[:question_target] = 4
state[:completed_rounds] = 1
state[:pot] = 470
assert_equal(nil, choose.call('Bob'), 'Chased a small pool despite a large deficit')
state[:pot] = 1000
assert(choose.call('Bob'), 'A valuable carried pool did not change the actual losing bot decision')
state[:completed_rounds] = 3
assert_equal('A', choose.call('Bob').fetch('answer'), 'Did not secure a decisive final question')
state[:cash] = [400, 900]
assert(choose.call('Bob')&.fetch('answer') != 'A', 'The leader needlessly risked the entire balance')
puts 'PASS reporting, reachable pool, all-in recovery, immediate elimination and final-question risk'
