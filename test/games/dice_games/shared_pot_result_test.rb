require_relative '../../support/cat_head_tail'
require_relative '../../support/shared_finish_feedback'
require_relative '../../../games/blackjack_dice'
require_relative '../../../games/dice_poker'
require_relative '../../../lib/game_duration'

players = %w[Alice Carol Bob]
repo = CatHeadTailRepository.new(players)
[GameRoomGames::BlackjackDice.new, GameRoomGames::DicePoker.new].each do |game|
  blackjack = game.id == 'blackjack_dice'
  options = game.default_options.merge('round_limit'=>2, 'starting_chips'=>100, 'stake'=>10)
  options['scoring'] = 'chips' if blackjack
  session = {'options'=>JSON.generate(game.new_game_options(options)), 'created_at'=>1000}
  events, boundaries = [], []
  play = lambda do |actor, action, value|
    id = events.size + 1
    events << cht_event(id, actor, action, value).merge('__game_time'=>1000 + 5 * id)
  end
  2.times do |round|
    seats = players.rotate(round)
    play.call(players.first, 'ante', blackjack ? '' : (round+1).to_s)
    check_pot = -> { seats.each { |player| play.call(player, 'bet', 'check|0') } }
    check_pot.call if blackjack
    seats.each do |player|
      low = round.zero? && player == 'Carol'
      dice = blackjack ? (low ? '2,3' : '6,6') : (low ? '1,2,3,4,5' : '6,6,6,6,6')
      play.call(player, 'roll', dice)
      play.call(player, 'stand', blackjack ? '' : (round+1).to_s)
    end
    check_pot.call unless blackjack
    replay = game.replay(session, events, repo)
    before = game.replay(session, events[0...-1], repo)
    assert(replay.accepted_events == events, 'Round includes a rejected action')
    boundaries << events.size
    expected_ids = round.zero? ? [boundaries.first, nil] : boundaries
    assert(game.round_timing_event_ids(replay, repository: repo) == expected_ids, 'Missing paid pot in round timing')
    duration = GameRoomDuration.text('round', game: game, replay: replay, session: session,
      repository: repo, now: 1003 + 5 * events.size)
    assert(duration == (round.zero? ? 'Round duration: 3 seconds.' : 'Round duration: 50 seconds.'), 'Wrong round duration')
    assert(replay.state[:chips] == {'Alice'=>105, 'Carol'=>90, 'Bob'=>105}, 'Round pot was not settled exactly once')
    SharedFinishFeedback.check(game, before, replay, %w[Alice Bob]) if round == 1
  end
end
puts 'PASS paid pots start the next round clock, split wins are distinct from a draw, observers stay silent'
