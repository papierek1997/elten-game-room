require_relative '../../support/dealt_card_games'
include GameRoomTest::Assertions
%w[classic coinchee].each do |variant|
  t = GameRoomTest::DealtCardTable.new('belote', count:4, options:{'variant'=>variant})
  g, actor = t.game, t.replay.current_player
  key = ->(user) { g.game_shortcuts(t.replay, user).find { |s| s.key=='p' && s.modifiers.to_a.empty? } }
  assert_equal(nil, key.call('Observer'))
  pass = key.call(actor)
  assert(pass && pass.payload['choice']=='pass', 'Missing P action for a bidder')
  assert_equal(:ok, t.act(actor, {'kind'=>pass.action_kind,'action'=>pass.action_name}.merge(pass.payload)))
  speech = g.describe_event_for_display(t.events.last, t.repository, t.replay, 'Observer')
  assert_equal(1, speech.count("#{actor} passes."))
  assert_equal(nil, key.call(actor))
end
puts 'PASS ordinary and Coinchee Belote: P is only available to the bidder; the table hears the pass exactly once'
