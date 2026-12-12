require_relative '../../../games/spades'

game = GameRoomGames::Spades.new
players = %w[A B C]
view = Struct.new(:state, :accepted_events, :players)
plan = game.send(:spades_round_planner)
# A spade discarded on a different lead breaks the suit for everyone.
# Only a player leading the first spade proves a hand consisting of spades.
context = lambda do |cards|
  order = cards[2] == '2S' ? %w[A B C C] : %w[A B C A]
  log = [{'action'=>'deal'}] + cards.each_with_index.map do |card, index|
    {'action'=>'play', 'actor'=>order.fetch(index), 'value'=>card}
  end
  game.send(:bot_public_play_context, view.new({}, log, players))[:void_suits]
end
open_spade = context.call(%w[AC 4C 3C 2S])
raise 'A forced spade lead left an impossible diamond in the model' if plan.send(:hidden_card_allowed?, open_spade, 'A', '2D')
raise 'Other seats were restricted' unless plan.send(:hidden_card_allowed?, open_spade, 'C', '2D')
broken = context.call(%w[3C 4C 2S 3S])
raise 'A free spade lead wrongly excluded diamonds' unless plan.send(:hidden_card_allowed?, broken, 'C', '2D')
raise 'Failed to detect the missing clubs' if plan.send(:hidden_card_allowed?, broken, 'C', '6C')

state = {
  players: players, phase: :playing, round: 2, dealer_index: 0,
  current_player: 'A', spades_broken: true,
  options: game.default_options.merge('score_limit'=>10, 'team_size'=>0, 'omniscient_bots'=>true),
  scores: {'A'=>-100, 'B'=>-10, 'C'=>-110},
  bids: {'A'=>11, 'B'=>4, 'C'=>11},
  tricks: {'A'=>11, 'B'=>4, 'C'=>0},
  hands: {'A'=>%w[4D QD], 'B'=>%w[6D], 'C'=>%w[KD]},
  current_trick: [{player: 'B', card: '3D'}, {player: 'C', card: '5D'}]
}
replay = view.new(state, [], players)
round = game.bot_decision_context(replay, 'A').fetch(:round_plan)
raise "Missing exact solution: #{plan.last_failure.inspect}" unless round[:exact_decision]
move = game.bot_strategy.choose(actions: game.legal_actions(replay, 'A'), game: game, actor: 'A',
  replay: replay, random_source: GameRoomRandom::SeededSource.new(7))
# QD wins the penultimate trick and the match 31:30. 4D gives C both
# remaining tricks, leaving A and B tied at 30 and requiring another deal.
raise "Declined a match win: #{round[:raw_scores]}" unless move['card'] == 'QD'

puts 'PASS Spades: a forced match win takes priority over catching up to a tie'
