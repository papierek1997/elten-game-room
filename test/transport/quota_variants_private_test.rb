require_relative '../support/private_card_games'
require_relative '../../games/three_five_eight'

%w[mizerka four].each do |variant|
  game = GameRoomGames::ThreeFiveEight.new
  users = variant == 'four' ? %w[Alice Bob Carol Dave] : %w[Alice Bob Carol]
  h, runners = PrivateCardGamesTest.create(game, users: users,
    options: {'variant'=>variant}, random_values: Array.new(16,1), clock: ClockEventContract::ManualTime.new)
  begin
    2.times do |round|
      240.times do
        state = h.replay(users.first).state
        break if [:round_complete,:finished].include?(state[:phase])
        if state[:phase].to_s.start_with?('private_')
          PrivateCardGamesTest.tick(h,runners)
          next
        end
        actor = state[:current_player]
        mine = h.replay(actor)
        actions = game.legal_actions(mine,actor)
        selection = if state[:phase] == :quota_discard && state[:quota_discard_count] >= 2
          actions.last
        else actions.first
        end
        assert(selection, "#{variant}: no move in #{state[:phase]}")
        PrivateCardGamesTest.submit(h,runners,actor,selection)
        PrivateCardGamesTest.assert_private(h)
        users.each { |viewer| game.surface_spec(h.replay(viewer),viewer) }
      end
      state = h.replay(users.first).state
      assert(state[:phase] == :round_complete, "#{variant}: failed round #{round}: #{state[:phase]} #{state[:private_error]}")
      assert(state[:scores].values.sum.zero?, 'private scores not conserved')
      if variant == 'mizerka'
        users.each do |viewer|
          mine = h.replay(viewer)
          assert(mine.state[:quota_previous_exchange]&.last == 2, 'private draw lost the exchanged count')
          spoken = h.events(viewer).flat_map { |event| game.describe_event(event,h.repositories.fetch(viewer),mine,viewer) }
          users.each { |player| assert(spoken.count("#{player} exchanged 2 cards.") == round+1, 'private exchange result missing or duplicated') }
        end
      end
      assert(h.events(users.first).size == h.replay(users.first).accepted_events.size, 'private event refused')
      if round == 0
        h.view(users.first).next_random_values = Array.new(16,1)
        16.times { PrivateCardGamesTest.tick(h,runners) }
      end
    end
  ensure
    runners.each_value(&:close)
  end
end
puts 'PASS private quota variants: two deals each, native draws and exchange, all perspectives'
