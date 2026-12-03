require_relative '../support/private_card_games'
require_relative '../../games/three_five_eight'

%w[mizerka four].each do |variant|
  game=GameRoomGames::ThreeFiveEight.new
  users=variant=='four' ? %w[Alice Bob Carol Dave] : %w[Alice Bob Carol]
  h,runners=PrivateCardGamesTest.create(game,users:users,options:{'variant'=>variant},random_values:Array.new(16,1),clock:ClockEventContract::ManualTime.new)
  forged=false
  begin
    200.times do
      replay=h.replay(users.first)
      break if replay.state[:private_error]
      assert(replay.state[:phase]!=:round_complete,'round scored before detecting an illegal play')
      if replay.state[:phase].to_s.start_with?('private_')
        PrivateCardGamesTest.tick(h,runners)
        next
      end
      actor=replay.current_player
      mine=h.replay(actor); state=mine.state
      actions=game.legal_actions(mine,actor)
      if !forged && state[:phase]==:playing && state[:current_trick].any?
        illegal=(state[:hands][actor]-game.send(:legal_cards,state,actor)).first
        receipt=illegal && GameRoomPrivateCardLedger.locate(state,actor,illegal)
        if receipt
          assert(game.action_for({'action'=>'play','card'=>illegal},mine,actor).first!=:ok,'honest input accepted a revoke')
          h.write(actor,[GameRoomPrivateCards.command('play',illegal,operation:'reveal',**receipt)])
          forged=true
          next
        end
      end
      choice=state[:phase]==:quota_discard ? actions.last : actions.first
      PrivateCardGamesTest.submit(h,runners,actor,choice)
    end
    assert(forged,'no authenticated illegal-suit fixture')
    users.each do |viewer|
      replay=h.replay(viewer)
      assert(replay.state[:private_error]==:invalid_round,"#{variant}: audit did not reject illegal play")
      assert(replay.state[:scores].values.all?(&:zero?),'invalid deal contributed points')
      assert(!replay.finished? && replay.winner.nil?,'invalid deal exposed winner')
    end
  ensure
    runners.each_value(&:close)
  end
end
puts 'PASS authenticated illegal-suit moves cannot score either quota variant'
