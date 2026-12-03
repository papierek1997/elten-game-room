require_relative '../support/elten_array_shuffle'
require_relative '../support/assertions'
require_relative '../../games/catalog'
require_relative '../../lib/game_simulation'
include GameRoomTest::Assertions

{'hearts'=>4, 'belote'=>4, 'jass'=>4, 'french_tarot'=>4, 'bouillabaisse'=>4,
 'spades'=>4, 'three_five_eight'=>3, 'tysiac'=>3, 'bridge'=>4}.each do |id, count|
  g = GameRoomGames::CATALOG.build(id)
  players = %w[Alice Bob Carol Dave].first(count)
  env = GameRoomSimulation::Environment.new_game(game:g, players:players, seed:42)
  toggle = false
  g.trick_speech_preferences = -> { {'compact_trick_speech'=>toggle} }
  shortcut = ->(v) { g.game_shortcuts(v, 'Observer').find { |s| s.key == 'l' && s.modifiers == [:control] } }
  assert_equal('No trick has been completed in this deal.', shortcut.call(env.replay).message, id)
  assert_equal(:toggle_compact_trick_speech, g.personal_settings_action)
  found, normal_play = false, false
  tested_pass = false
  130.times do
    actor = env.active_actor
    actions = env.legal_actions
    pick = actions.find { |a| a['kind']=='card' } ||
      actions.find { |a| !a.values.any? { |s| s.to_s.match?(/\A(pass|double|redouble)\z/i) } } || actions.first
    if id == 'bridge' && env.replay.state[:phase] == :bidding
      call = env.replay.state[:calls].empty? ? '1C' : 'P'
      pick = actions.find { |a| a['call'] == call }
    end
    if id == 'tysiac' && !tested_pass && env.replay.state[:phase] == :bidding
      pass = g.game_shortcuts(env.replay, actor).find { |s| s.key=='p' && s.modifiers.to_a.empty? }
      if pass
        pick = {'kind'=>pass.action_kind,'action'=>pass.action_name}.merge(pass.payload)
        assert(!g.game_shortcuts(env.replay,'Observer').any? { |s| s.key=='p' && s.modifiers.to_a.empty? }, 'Observer can pass')
        tested_pass = true
      end
    end
    assert(pick, "#{id}: no legal input in #{env.replay.state[:phase]}")
    event_count = env.events.length
    assert_equal(:ok, env.step(pick), id)
    view = env.replay
    env.events.drop(event_count).each do |event|
      entries = GameRoomSnapshot.history_for_event(view.history, env.repository.event_id(event))
      if (play = entries.find { |entry| entry.kind == :play })
        toggle = false
        canonical = g.describe_event(event, env.repository, view, 'Observer')
        full = g.describe_event_for_display(event, env.repository, view, 'Observer')
        toggle = true
        short = g.describe_event_for_display(event, env.repository, view, 'Observer')
        assert_equal(canonical, g.describe_event(event, env.repository, view, 'Observer'), "#{id}: canonical record was shortened")
        normal_play ||= full != short && Array(short).any? { |s| !players.any? { |name| s.include?(name) } }
      end
      next unless (won = entries.find { |entry| entry.kind == :trick })
      cards, winner = g.send(:completed_trick_data, view)
      assert_equal(count, cards&.size, "#{id}: last trick card count")
      assert_equal(won.actor, winner, "#{id}: last trick winner")
      result = shortcut.call(view).message
      assert(result.end_with?("Trick taken by #{winner}."), "#{id}: last trick must end in the winner, got #{result}")
      assert_equal(cards.map { |c| g.send(:trick_card_name,c) }.join(', ')+'. ', result.split('Trick taken by ').first, id)
      found = true
    end
    break if found && normal_play
  end
  assert(found && normal_play, "#{id}: no completed trick or no compact spoken play")
  assert(tested_pass, 'P never became usable during Tysiac bidding') if id == 'tysiac'
end
puts 'PASS shortcut, chronological public cards, winner last, compact-only speech and unabridged history across nine trick games'
