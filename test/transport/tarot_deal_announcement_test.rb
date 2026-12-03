require_relative '../support/private_card_games'
require_relative '../../games/french_tarot_support/french_tarot_table'
%w[en pl cs es ru].each do |language|
 GameRoomLocalization.boot(settings:{'interface_language'=>language},host_language:language)
 game=GameRoomGames::FrenchTarotTable.new
 h,runners=PrivateCardGamesTest.create(game,users:%w[Alice Bob Carol Dan],options:{'round_limit'=>2},clock:ClockEventContract::ManualTime.new)
 begin
  checked=[]
  600.times do
   replay=h.replay('Alice')
   break if replay.finished?
   state=replay.state
   if state[:phase]==:bidding && state[:bid_count].zero? && !checked.include?(state.fetch(:completed_deals,0))
    number=state.fetch(:completed_deals,0)+1
    shortcut=game.custom_game_shortcuts(replay,'Alice').find { |item| item.key=='r' && item.modifiers.include?(:shift) }
    assert(shortcut.message.include?(number.to_s) && shortcut.message.include?('2'),'deal limit missing')
    h.users.each do |viewer|
     mine=h.replay(viewer)
     spoken=h.events(viewer).flat_map { |event| game.describe_event(event,h.repositories.fetch(viewer),mine,viewer) }
     assert(spoken.count(shortcut.message)==1,"#{language}: start announcement absent or duplicated")
    end
    checked << number-1
   end
   if state[:phase].to_s.start_with?('private_') || state[:phase]==:round_complete
    PrivateCardGamesTest.tick(h,runners)
   else
    actor=replay.current_player
    actions=game.legal_actions(h.replay(actor),actor)
    selection=state[:phase]==:bidding ? actions.find { |a| a['choice']==(state[:bid_count].zero? ? 'garde_sans' : 'pass') } : actions.first
    PrivateCardGamesTest.submit(h,runners,actor,selection)
   end
  end
  assert(checked==[0,1],"#{language}: both private deals were not checked: #{checked.inspect}")
 ensure
  runners.each_value(&:close)
 end
end
puts 'PASS Tarot automatic deal 1/2 and 2/2 announcements for all private viewers and languages'
