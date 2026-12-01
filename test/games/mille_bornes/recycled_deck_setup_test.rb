require_relative '../../../games/mille_bornes'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
game = GameRoomGames::MilleBornes.new
zeros = game.class::CARD_ORDER.to_h { |type| ["#{type}_cards", 0] }
settings = ->(counts) { game.normalize_options(zeros.merge('custom_deck'=>true,'recycle_discard'=>true,'target_score'=>100).merge(counts)) }
[['100',5], ['200',5]].each do |distance,count|
  options = settings.call('go_cards'=>8, "#{distance}_cards"=>count)
  assert(game.validation_error(options,player_count:2).to_s.include?('before anyone could score'))
  assert_equal(nil,game.validation_error(options,player_count:2,recorded:true),'An existing deal was reinterpreted')
  assert_equal(nil,game.validation_error(options.merge('recycle_discard'=>false),player_count:2))
end
assert_equal(nil,game.validation_error(settings.call('go_cards'=>8,'100_cards'=>10),player_count:2))
assert_equal(nil,game.validation_error(settings.call('go_cards'=>9,'100_cards'=>6,'200_cards'=>2),player_count:2))
# With no pile left, the first person can play a safety and score normally.
fully_dealt=settings.call('go_cards'=>11,'right_of_way_cards'=>1)
assert_equal(nil,game.validation_error(fully_dealt,player_count:2))
assert_equal(nil,game.validation_error(fully_dealt))
eighteen=settings.call('go_cards'=>17,'right_of_way_cards'=>1)
assert(game.validation_error(eighteen,player_count:2))
assert_equal(nil,game.validation_error(eighteen,player_count:3))
assert_equal(nil,game.validation_error(eighteen))
assert(game.validation_error(fully_dealt.merge('go_cards'=>12),player_count:2))
assert(game.validation_error(settings.call('go_cards'=>12),player_count:2,recorded:true))
old = settings.call('100_cards'=>13, 'driving_ace_cards'=>1)
assert_equal(nil,game.validation_error(old,player_count:2),'A non-moving deck can still earn safety points')
current = game.new_game_options(old)
state = game.send(:initial_state,%w[Alice Bob],current)
state.merge!(phase: :playing, current_player: 'Alice', round: 1, hands: {'Alice'=>['driving_ace:1','100:1'], 'Bob'=>['100:2']})
assert_equal(nil,game.send(:round_end_reason,state),'Ended before the safety could score')
state[:hands]['Alice'].shift
state[:spent] << 'driving_ace:1'
state[:tracks].first[:safeties] << 'driving_ace'
assert_equal(:stationary,game.send(:round_end_reason,state))
assert_equal(nil,game.send(:round_end_reason,state.merge(options: old)),'Old recordings changed')
assert_equal(nil,game.send(:round_end_reason,state.merge(reaction: {unit: 0})),'A live safety response was skipped')
assert_equal(nil,game.send(:round_end_reason,state.merge(private_bonus:'Alice')),'A private draw was skipped')
%w[go instant_repair right_of_way puncture_proof].each do |type|
  updated = game.new_game_options(old.merge('include_instant_repairs'=>true, "#{type}_cards"=>1))
  assert_equal(nil,game.send(:round_end_reason,state.merge(options:updated)),"Ignored #{type}")
end
state[:tracks].first[:safeties] << 'right_of_way'
assert_equal(nil,game.send(:round_end_reason,state),'A repair can restart a vehicle with Right of way')
puts 'PASS custom recycled decks, reachability, two 200-mile limit, empty-pile safeties and archived rules'
