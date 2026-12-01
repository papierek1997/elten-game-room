require_relative '../../../games/mania_pisania'
require_relative '../../../lib/mania_pisania/practice'
require_relative '../../../lib/saved_game_archive'
require_relative '../../../lib/tournaments/game_result'
require_relative '../../support/sequence_random'
require_relative '../../support/final_event_transcript'

def type_words(options, count, multiplayer)
  time = 10.0
  source = GameRoomTyping::TextLibrary::BUILTIN.fetch(options.fetch('text')).fetch('text')
  attempt = GameRoomTyping::Practice.new(options:options, word_bank:nil, seed:1, multiplayer:multiplayer, text:source, clock:-> { time })
  attempt.start
  count.times do
    (attempt.current_word + ' ').each_char { |char| time += 0.1; attempt.input(char) }
  end
  attempt.finish
  raise 'Unexpected practice results' unless attempt.result.values_at('words', 'errors') == [count, 0]
  attempt.result
end

[[2], [2,2,1], [1,1,1], [0,0,0], [2,1,1]].each do |counts|
  game = GameRoomGames::ManiaPisania.new
  players = %w[Alice Bob Carol].take(counts.size)
  repo = GameRoomSavedGameArchive::ReplayRepository.new
  options = game.table_creation_options('variant'=>'free', 'text'=>'apple_tree', 'input'=>'keyboard')
  session = {'__id'=>82, '__players'=>players, '__table_owner'=>players.first, 'options'=>JSON.generate(options)}
  context = GameRoomGames::ActionContext.new(random_source:GameRoomRandom::SequenceSource.new([1]*4))
  events = []
  replay = game.replay(session, events, repo)
  submit = lambda do |actor, action|
    status, plan = game.action_for(action, replay, actor, context:context)
    raise "Rejected #{action['action']}: #{status}" unless status == :ok
    plan.events.each { |cmd| events << {'id'=>events.size + 1, 'actor'=>actor, 'action'=>cmd.action, 'value'=>cmd.value} }
    replay = game.replay(session, events, repo)
    raise 'A submitted action was not accepted' unless replay.accepted_events == events
  end
  submit.call(players.first, {'kind'=>'command', 'action'=>'start'})
  players.each_with_index do |actor, i|
    before = replay
    submit.call(actor, {'kind'=>'typing', 'action'=>'result', 'round'=>1,
      'result'=>type_words(options, counts[i], players.size > 1)})
    if players.one?
      said = FinalEventTranscript.read(game, repo, session, before, replay, actor)
      raise 'Solo results spoken twice, or incomplete' unless said.size == 1 && said.first.include?('2 words, 0 errors') && said.first.include?('Score:')
      raise 'Original result vanished from solo history' unless replay.history.count { |h| h.text.include?('2 words, 0 errors') } == 1
    elsif i.zero?
      said = FinalEventTranscript.read(game, repo, session, before, replay, 'Bob')
      raise 'An early multiplayer submission went silent' unless said.one? && said.first.start_with?("Alice: #{counts[i]} words") && !replay.finished?
    end
  end
  raise 'The last submission did not finish the game' unless replay.finished?
  next if players.one?
  result = GameRoomTournaments::GameResult
  args = {game:game, replay:replay, players:players.map { |p| {'account'=>p.downcase} },
    options:options, events:events, event_count:events.size}
  summary = result.from_replay(**args, result_policy:result::CURRENT_RESULT_POLICY)
  case counts
  when [2,2,1]
    raise 'Wrong joint winners in play or history' unless game.result_text(replay) == 'Winners: Alice, Bob' &&
      replay.history.select { |line| line.kind == :result }.map(&:text) == ['Winners: Alice, Bob']
    raise 'Lower-scoring third seat shared the win' unless summary.values_at('winners','draw','places','scores') ==
      [%w[alice bob], false, [%w[alice bob], ['carol']], nil]
    %w[game-owned-result-v7 game-owned-result-v8].each do |policy|
      older = result.from_replay(**args, result_policy:policy)
      raise "An older #{policy} receipt changed retroactively" unless older['draw'] && older['winners'].empty? && !older.key?('places')
    end
  when [2,1,1]
    raise 'Single winner / shared second place lost' unless summary['places'] == [['alice'], %w[bob carol]]
  else
    raise 'A full tie is still a draw, including when nobody typed' unless summary['draw'] && summary['winners'].empty?
  end
end
puts 'PASS actual typing submissions: solo detail once, public report, current shared win, preserved v8/v7 receipts'
