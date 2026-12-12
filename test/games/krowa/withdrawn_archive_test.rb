require_relative '../../support/krowa'
require_relative '../../../lib/saved_games'

%w[race tower].each do |variant|
  first = KrowaTestGame.new(variant: variant, players: %w[Alice Bob])
  assert(first.automatic == :ok && first.guess('Alice', 'las') == :ok && first.automatic == :ok,
    'Missing previously scored attempt')
  saves = SavedGames.new(first.program, owner: 'Alice')
  snapshot = Struct.new(:session, :events).new(first.session, first.events)
  row = saves.put(game: first.game, table: {'owner'=>'Alice', 'name'=>'Krowa'},
    snapshot: snapshot, repository: first.repository, now: first.context.now.to_i + 1)
  newer = ->(active, retired) do
    bank = GameRoomGames::KrowaWordBank.new(GameRoomKrowa::WordRepository.new(active, retired: retired))
    GameRoomGames::Krowa.new(bank: bank)
  end
  game = newer.call(%w[kot dom], %w[las sok])
  restored = saves.restored_data(row, game: game, table_id: 45, now: first.context.now.to_i + 40)
  archive = restored[:events].map { |e| GameRoomSessionClock.archived_event(e) }
  replay = game.replay(first.session, archive, first.repository)
  assert(replay.state[:attempts].map { |trial| trial[:word] } == ['las'], 'Lost the original scored guess')
  selection = {'kind'=>'question', 'action'=>'submit', 'question_id'=>'krowa-answer-1'}
  %w[las sok].each do |word|
    status, = game.action_for(selection.merge('answer'=>word), replay, 'Bob', context: first.context)
    assert(status == :unknown_noun, 'An archived guess admitted an ordinary withdrawn attempt')
    forged = {'id'=>100, 'actor'=>'Bob', 'action'=>'krowa_guess', 'value'=>"1|1|#{word}|0"}
    assert(game.replay(first.session, archive + [forged], first.repository).state[:pending].empty?,
      'A new event reused the old dictionary')
  end
  assert(game.action_for(selection.merge('answer'=>'dom'), replay, 'Bob', context: first.context).first == :ok,
    'Normal play did not resume')
  [newer.call(%w[kot dom], []), newer.call(%w[las dom], ['kot'])].each do |invalid|
    begin
      saves.validate(row, game: invalid)
      raise 'Unexpected saved noun or unplayable current answer was accepted'
    rescue ArgumentError
    end
  end
end
puts 'PASS saved scored Krowa guesses: withdrawn attempts retained only in archives'
