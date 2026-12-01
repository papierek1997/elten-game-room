require_relative '../../support/assertions'
require_relative '../../../lib/game_simulation'
require_relative '../../../games/cribbage_support/cribbage_table'
include GameRoomTest::Assertions

game = GameRoomGames::CribbageTable.new
players = %w[Alice Bob Carol]
env = GameRoomSimulation::Environment.new_game(game: game, players: players, seed: 1)
stages = []
go_outcomes = []
100.times do
  view = env.replay
  break if view.state[:round] > 1 || view.finished?
  if view.state[:phase] == :manual_count
    event = env.events.last
    actor = view.current_player
    common = game.describe_event(event, env.repository, view, 'Observer')
    assert(common.any? { |s| s.start_with?("#{actor} counts") })
    assert(common.none? { |s| s.include?('Press Enter') }, 'The observer cannot enter this score')
    players.each do |viewer|
      messages = game.describe_event(event, env.repository, view, viewer)
      assert_equal(viewer == actor, messages.any? { |s| s.include?('Press Enter to give the score.') })
      assert_equal(viewer == actor, game.custom_game_shortcuts(view, viewer).any? { |s| s.action_name == 'crib_count' })
    end
    assert(view.history.none? { |entry| entry.text.to_s.include?('Press Enter to give the score.') },
      'A personal instruction was stored in the public game history')
    stages << actor
  end
  action = env.legal_actions.first
  acting = env.active_actor
  assert_equal(:ok, env.step(action))
  if action['action'] == 'crib_go'
    after = env.replay
    event = env.events.reverse.find { |row| row['action'] == 'crib_go' }
    assert_equal(acting, env.repository.actor_of(event))
    expected = "#{acting} says Go."
    accepted_id = env.repository.event_id(event)
    entries = after.history.select { |line| line.event_id == accepted_id }
    assert_equal(expected, entries.first&.text, 'Go must be public before its score or next turn')
    (players + ['Observer']).each do |viewer|
      assert_equal(1, game.describe_event(event, env.repository, after, viewer).count(expected))
    end
    go_outcomes << (after.state[:sequence].empty? ? :reset : :continue)
  end
end
assert_equal(4, stages.size, 'Expected one stage for each hand and one for the crib')
assert_equal(%i[continue reset], go_outcomes.uniq.sort)
# A correct zero is still a player's explicitly confirmed count. With a
# following hand its confirmation precedes the prompt; on the last crib it
# stands alone. Ordinary unscored plays must not announce a zero.
[[2, :crib], [5, :hand]].each do |seed, target|
  env = GameRoomSimulation::Environment.new_game(game: game, players: %w[Alice Bob], seed: seed)
  found = false
  32.times do
    before = env.replay
    action = env.legal_actions.first
    actor = env.active_actor
    matching = action['action'] == 'crib_count' && action['points'] == 0 &&
      ((action['stage'] == 2) == (target == :crib))
    assert_equal(:ok, env.step(action))
    next unless matching
    after = env.replay
    event = env.events.reverse.find { |row| row['action'] == 'crib_count' }
    expected = "#{actor} received 0 points."
    %w[Alice Bob Observer].each do |viewer|
      messages = game.describe_event_for_display(event, env.repository, after, viewer)
      assert_equal(expected, messages.first, 'A confirmed count of zero disappeared')
      assert_equal(1, messages.count(expected))
    end
    found = true
    break
  end
  assert(found, "Missing genuine zero-point #{target} in the fixture")
end
puts 'PASS Cribbage: only the current scorer gets the actionable prompt; neutral public history and spectator view'
