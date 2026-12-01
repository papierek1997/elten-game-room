require_relative '../support/tournament_elimination_model'
require_relative '../../games/yahtzee'

game = GameRoomGames::Yahtzee.new
bot = 'bot:1:3:pl03'
[%w[Alice], %w[Carol Alice]].each do |opponents|
  match = TournamentEliminationModel::Fixture.new(game, players: opponents + [bot],
    options: {'matches'=>1, 'extra_categories'=>false, 'upper_bonus'=>false})
  match.eliminate('Carol') if opponents.include?('Carol')
  (GameRoomGames::Yahtzee::STANDARD_CATEGORIES - ['chance']).each do |category|
    ['Alice', bot].each do |player|
      match.append(player, 'roll', '1,2,3,4,5')
      match.append(player, 'score', category)
    end
  end
  match.append('Alice', 'roll', '1,3,4,4,6')
  match.append('Alice', 'score', 'chance')
  2.times { match.append(bot, 'roll', '2,3,4,4,6') }
  replay = match.replay
  decision = game.bot_strategy.choose(actions: game.legal_actions(replay, bot), actor: bot,
    game: game, replay: replay, random_source: GameRoomRandom::SeededSource.new(17))
  raise 'Bot risked a guaranteed win' unless decision.values_at('action', 'category') == %w[score chance]
  result = match.perform(bot, decision)
  raise 'Wrong final scores' unless result.finished? && result.winner == bot &&
    game.participant_scores(result).values_at(bot, 'Alice') == [104, 103]
end
puts 'PASS final scoring decision, with and without a former third player'
