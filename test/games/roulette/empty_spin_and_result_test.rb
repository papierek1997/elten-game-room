require_relative '../../support/dice_games'
require_relative '../../support/shared_finish_feedback'
require_relative '../../../games/roulette'
require_relative '../../../lib/game_round_pause'
require_relative '../../../lib/game_duration'
include DiceGamesSupport

game = GameRoomGames::Roulette.new
players = %w[Alice Carol Bob]
repository = DiceGamesSupport::Repository.new(players)
%w[casino social].each do |mode|
  session = dice_session(game, round_limit: 2, starting_chips: 100, mode: mode).merge('created_at'=>1000)
  events = []
  action = lambda do |actor, kind, value|
    id = events.size + 1
    events << dice_event(id, actor, kind, value).merge('__game_time'=>1000 + 5 * id)
  end
  players.each { |p| action.call(p, 'ready', '1') }
  action.call('Alice', 'spin', '8')
  replay = game.replay(session, events, repository)
  check(replay.accepted_events == events && replay.state[:round] == 2, 'A spin without bets must advance the round')
  check(GameRoomRoundPause.new(repository).active?(game: game, replay: replay, session: session, now: 1023),
    'No pause after the spin without stakes')
  check(GameRoomDuration.text('round', game: game, replay: replay, session: session, repository: repository,
    now: 1023) == 'Round duration: 3 seconds.', 'Unstaked spin did not reset the round clock')
  players.rotate.each do |p|
    action.call(p, 'bet', "2|#{p == 'Carol' ? 'black' : 'red'}|10")
    action.call(p, 'ready', '2')
  end
  before = game.replay(session, events, repository)
  action.call(mode == 'social' ? 'Carol' : 'Alice', 'spin', '8')
  final = game.replay(session, events, repository)
  check(final.accepted_events == events, 'Final spin was rejected')
  balances = final.state[:chips].values_at(*players)
  check(balances == (mode == 'casino' ? [220,180,220] : [210,180,210]), 'Wrong final half-chip balances')
  SharedFinishFeedback.check(game, before, final, %w[Alice Bob])
end
puts 'PASS no-stakes spin, countdown and split win in casino and social play'
