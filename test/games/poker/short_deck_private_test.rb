require_relative '../../support/private_card_games'
require_relative '../../../games/poker'
require_relative '../../support/elten_array_shuffle'

game=GameRoomGames::Poker.new
all_in = {'starting_chips'=>100, 'ante'=>100}
[['draw', {}], ['holdem', {}], ['draw', all_in], ['draw', all_in.merge('draw_five'=>true)]].each do |variant, settings|
  users = %w[Alice Bob Carol Dave].take(settings['draw_five'] ? 3 : 4)
  h,runners=PrivateCardGamesTest.create(game,users:users,options:{'deck'=>'nine','variant'=>variant}.merge(settings))
  exchanges=0
  begin
    100.times do
      replay=h.replay('Alice')
      break if [:hand_complete,:finished].include?(replay.state[:phase])
      if replay.state[:phase].to_s.start_with?('private_') || game.send(:private_waiting?,replay.state)
        PrivateCardGamesTest.tick(h,runners)
        next
      end
      actor=replay.current_player
      mine=h.replay(actor)
      assert(mine.state[:hands][actor].all? { |card| %w[9 T J Q K A].include?(card[0]) },'Private short deck contains a low card')
      actions=game.legal_actions(mine,actor)
      if mine.state[:phase]==:exchange
        cards=mine.state[:hands][actor].first(settings['draw_five'] ? 5 : 3)
        action={'kind'=>'card_packet','action'=>'exchange','cards'=>JSON.generate(cards)}
        exchanges+=1
      else
        action=actions.find { |a| %w[check call].include?(a['action']) }
      end
      assert(action,'Missing short-deck native action')
      PrivateCardGamesTest.submit(h,runners,actor,action)
      PrivateCardGamesTest.tick(h,runners)
    end
    replay=h.replay('Alice')
    assert([:hand_complete,:finished].include?(replay.state[:phase]),'Native short-deck hand stalled')
    all=replay.state[:hands].values.flatten+replay.state[:community]
    assert(all.all? { |card| %w[9 T J Q K A].include?(card[0]) },'Short-deck showdown contains low cards')
    assert_equal(users.size,exchanges,'Not every short-deck hand was exchanged') if variant=='draw'
    assert_equal(users.size * 5, all.uniq.length, 'Lost or duplicated a replacement') if settings['draw_five']
    assert(replay.state[:recycle]>0,'Short deck did not exercise discard recycling') if variant=='draw'
    assert_equal(h.events('Alice').size,replay.accepted_events.size,'Native short deck rejected an accepted write')
    if settings['ante']
      repository = h.repositories.fetch('Alice')
      snapshot = repository.snapshot_for(h.session)
      pending = []
      snapshot.events.each_with_index do |event, index|
        next unless %w[deal exchange].include?(event['action'])
        partial = game.replay(snapshot.session, snapshot.events.take(index + 1), repository)
        next if [:hand_complete, :finished].include?(partial.state[:phase])
        users.each do |user|
          next unless partial.state[:hands].fetch(user).empty?
          pending << event['action']
          assert(!game.eliminated_from_game?(partial, user), "Eliminated before private #{event['action']} delivery")
          assert_equal('all in', game.participant_status(partial, user))
          message = game.custom_game_shortcuts(partial, user).find { |item| item.key == 'h' }.message
          assert_equal(game.send(:private_status_text, partial.state), message, "Misleading player list during #{event['action']}")
        end
      end
      assert(pending.include?('deal'), 'Did not observe private initial delivery')
      assert(pending.include?('exchange'), 'Did not observe private replacements') if settings['draw_five']
      users.each do |user|
        assert_equal(replay.state[:stacks].fetch(user).zero?, game.eliminated_from_game?(replay, user))
      end
    end
  ensure
    runners.each_value(&:close)
  end
end
puts 'Native short-deck Poker: private deals, both variants, all-in exchanges of 3 or 5 cards, recycling and showdown passed.'
