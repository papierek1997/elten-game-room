require_relative '../support/tournament_elimination_model'
require_relative '../../games/ludo'
require_relative '../../games/ludo_two_gates'

check = TournamentEliminationModel.method(:assert)
[GameRoomGames::Ludo, GameRoomGames::LudoTwoGates].each do |klass|
  f = TournamentEliminationModel::Fixture.new(klass.new)
  size = f.game.send(:pawns_per_player)
  status = ->(name) { f.game.tournament_forfeit_continuation(f.replay, losing_unit: name, options: f.options)['status'] }
  check.call(status.call('Alice') == 'continue', 'four seats must continue')
  check.call(status.call('Watcher') == 'unsupported', 'an observer is not a unit')
  f.refuse('Alice', 'tournament_elimination', '[0]')
  ['[]', '[0,0]', '[4]', 'null'].each { |value| f.refuse('Alice', 'tournament_elimination', value, '__tournament_elimination' => true) }

  # Alice leaves with an unanswered six; her pawns and her turn go with her.
  f.append('Alice', 'roll', '6')
  check.call(f.replay.state[:phase] == :moving, 'the fixture is not choosing a pawn')
  earlier = f.replay
  f.eliminate('Alice')
  replay = f.replay
  check.call(earlier.state[:pawns][0].length == size && !earlier.state.key?(:tournament_eliminations), 'elimination changed an earlier replay')
  check.call(replay.state[:pawns].map(&:length) == [0, size, size, size], 'the eliminated pawns stayed on the board')
  check.call(replay.current_player == 'Bob' && replay.state[:phase] == :awaiting_roll && replay.state[:roll].nil?, 'the abandoned turn did not pass on')
  check.call(replay.players == f.players && !replay.finished?, 'the original roster changed')
  check.call(f.game.eliminated_from_game?(replay, 'Alice'), 'the seat is not marked as eliminated')
  check.call(replay.history.last.text == 'Alice left this game.', 'history does not record the departure')
  shortcuts = f.game.game_shortcuts(replay, 'Bob')
  check.call(shortcuts.find { |key| key.key == 'p' && key.modifiers == [:shift] }.message.include?('Alice: out of the game'), 'positions still describe removed pawns')
  check.call(shortcuts.find { |key| key.key == 's' }.message.start_with?('Alice: out of the game'), 'the score still counts removed pawns')
  check.call(f.game.game_shortcuts(replay, 'Alice').none? { |key| %w[p v].include?(key.key) && key.modifiers.empty? }, 'an eliminated player is offered own pawns')
  f.refuse('Alice', 'roll', '6')

  # A later seat leaves outside its turn; the circuit then skips both.
  f.eliminate('Carol')
  f.assert_roster(%w[Bob Dave])
  check.call(f.replay.current_player == 'Bob', 'another player leaving moved the turn')
  f.append('Bob', 'roll', '2')
  check.call(f.replay.current_player == 'Dave', 'the turn went to an eliminated seat')
  f.append('Dave', 'roll', '2')
  check.call(f.replay.current_player == 'Bob', 'the turn did not return to Bob')
  check.call(status.call('Bob') == 'cannot_continue', 'the last opponent cannot leave a continuing game')

  # The remaining two finish naturally through the ordinary reducer.
  rng = Random.new(99)
  replay = f.replay
  until replay.finished?
    actor = replay.current_player
    event = if replay.state[:phase] == :awaiting_roll
      f.event(actor, 'roll', rng.rand(1..6))
    else
      action = f.game.legal_actions(replay, actor).max_by { |choice| f.game.bot_action_score(replay, actor, choice) }
      f.event(actor, 'move_pawn', action['pawn'])
    end
    f.events << event
    replay = f.game.incremental_replay(replay, f.session, [event], f.repository)
    raise 'The game did not finish' if f.events.length > 20_000
  end
  check.call(%w[Bob Dave].include?(replay.winner), 'an eliminated player won')
  check.call(f.replay.to_h == replay.to_h, 'cold replay differs after elimination')
end
puts 'PASS Ludo tournament elimination: trusted marker, pawns removed, turn order, texts and natural finish in both games'
