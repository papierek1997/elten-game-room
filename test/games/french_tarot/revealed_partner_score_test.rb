require_relative '../../support/french_tarot'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

# These are completed ordinary deals, not hand-crafted assignments. At the
# marked move the announced totals cover only completed tricks, not the kitty.
cases = [
  [5, 1, 'garde_sans', [81, 'Declarer: 24. Defenders: 56.'], [444,-888,444,-444,444]],
  [6, 20, 'garde_sans', [78, 'Declarer: 17. Defenders: 63.'], [352,-352,352,352,-1056,352]],
  [6, 1, 'garde_sans', nil, [104,312,-208,208,-208,-208]], # two different partners
  [5, 2, 'garde', nil, [232,232,232,-928,232]], # declarer's own called card
  [5, 7, 'garde', nil, [-616,154,154,154,154]], # public kitty contains the call
  [5, 7, 'garde_sans', nil, nil] # same deal, unopened kitty: stay silent
]
cases.each do |n, seed, contract, point_check, final_scores|
  game = GameRoomGames::FrenchTarotTable.new
  seats = %w[Alice Bob Carol Dan Ed Fran].first(n)
  env = GameRoomTest::PrivateSimulation.new_game(game: game, players: seats, seed: seed,
    options: {'round_limit'=>1, 'tarot_player_counts'=>true, 'tarot_partners'=>true})
  kitty = env.replay.state.fetch(:kitty).dup
  seen, matched = {}, false
  until env.finished?
    view = env.replay
    state = view.state
    choices = env.legal_actions
    action = case state[:phase]
    when :bidding
      choices.find { |item| item['choice'] == (state[:bid_count].zero? ? contract : 'pass') }
    when :tarot_call
      choices.find { |item| item['choice'] == (state[:called_cards].empty? ? 'KC' : 'QH') }
    when :playing
      called = state[:called_cards]
      public_kitty = contract == 'garde' ? kitty : []
      known = (called - seen.keys - public_kitty).empty?
      [seats.first, 'Spectator'].each do |viewer|
        shortcut = game.custom_game_shortcuts(view, viewer).find { |item| item.key == 's' && item.modifiers == [:shift] }
        assert_equal(known, !shortcut.nil?, "Premature or missing score: #{[n, seed, contract, env.events.size]}")
        if point_check && env.events.size == point_check.first
          assert_equal(point_check.last, shortcut.message)
          matched = true
        end
      end
      choices.find { |item| !called.include?(item['card']) } || choices.first
    else choices.first
    end
    assert(action, 'Missing legal fixture action')
    if state[:phase] == :playing && state[:called_cards].include?(action['card'])
      seen[action.fetch('card')] = view.current_player
    end
    assert_equal(:ok, env.step(action))
  end
  final = env.replay
  assert(matched) if point_check
  assert_equal(final_scores, seats.map { |s| final.state[:scores].fetch(s) }) if final_scores
  partners = seen.values.uniq - [final.state[:taker]]
  assert_equal(partners.map { |name| "#{name} joins the declarer." }.sort,
    final.history.map(&:text).grep(/ joins the declarer\.$/).sort)
  assert_equal(final, game.class.new.replay(env.session, env.events, env.repository))
end
puts 'PASS Tarot called sides: public plays or shown kitty only, one announcement per partner, past tricks and final settlement'
