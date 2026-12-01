require_relative '../../support/tysiac_redeal_fixture'
require_relative '../../../lib/tournaments/game_result'

[%w[Alice Bob Carol], %w[Carol Bob Alice]].each do |players|
  f = TysiacRedealFixture.new({'score_limit'=>200}, players:players)
  [[3,150],[85,250]].each_with_index do |(seed, contract), deal|
    f.events << {'id'=>f.events.size+1, 'actor'=>players.first, 'action'=>'deal',
      'value'=>[deal+1, deal, '%032x' % seed].join('|')}
    while (v = f.replay).state[:phase] == :bidding
      actor = v.current_player
      bids = f.game.legal_actions(v,actor).map { |a| a['bid'] }
      bid = actor == 'Bob' ? contract : bids.include?('pass') ? 'pass' : 100
      assert(bids.include?(bid) && f.bid(bid) == :ok, 'Not a legal auction')
    end
    assert(f.replay.current_player == 'Bob' && f.move({'kind'=>'command','action'=>'surrender'}) == :ok,
      'Only the actual taker may surrender')
  end
  v = f.replay
  assert(v.finished? && v.draw && !v.winner && v.accepted_events.size == 11, 'Both leaders must finish together')
  assert(v.state[:scores] == {'Alice'=>200,'Bob'=>0,'Carol'=>200}, 'Wrong two-deal scores')
  [v.history.last.text, f.game.result_text(v)].each do |s|
    assert(s.include?('Alice') && s.include?('Carol') && !s.include?('Bob'), 'Missing or extraneous shared winner')
  end
  assert(f.game.bot_reward(v,'Alice') == 1 && f.game.bot_reward(v,'Bob') == -1, 'The bot did not recognize the shared win')
  assert(players.all? { |p| f.game.legal_actions(v,p).empty? && !f.game.automatic_action(v,p) }, 'Another move after the result')
  policy = GameRoomTournaments::GameResult
  outcomes = [policy::CURRENT_RESULT_POLICY, policy::WINNING_UNITS_RESULT_POLICY].map do |p|
    policy.from_replay(game:f.game,replay:v,options:v.state[:options],players:players.map { |u| {'account'=>u.downcase} },
      event_count:f.events.size,events:f.events,result_policy:p)
  end
  assert(outcomes.first['winners'].sort == %w[alice carol] &&
    outcomes.last['winners'] == [players.first.downcase], 'New result or already issued receipt changed incorrectly')
end
puts 'PASS Tysiac: two equal top finishers across two legal deals, either seat order, current and previous receipts'
