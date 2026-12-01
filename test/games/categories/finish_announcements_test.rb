require_relative '../../support/categories'
require_relative '../../support/sequence_random'
require_relative '../../support/final_event_transcript'

players = %w[Alice Bob]
[['master', 'shared'], ['rotating', 'shared'], ['rotating', 'extra_cycle']].each do |judge_mode, tie_mode|
  game = GameRoomGames::Categories.new
  options = game.table_creation_options('judge_mode'=>judge_mode, 'tie_mode'=>tie_mode, 'target_score'=>10,
    'category_set'=>'custom', 'custom_categories'=>['country'], 'round_category_count'=>1, 'round_time'=>0, 'answer_language'=>'en')
  assert(game.validation_error(options, player_count:2).nil?, 'Scenario must be a creatable game')
  repo = CategoriesRepository.new(players)
  session = {'__id'=>71, '__players'=>players, 'options'=>JSON.generate(options)}
  context = GameRoomGames::ActionContext.new(session_id:71, table_id:8, now:100,
    hidden_submissions:HiddenSubmissions::Vault.new(HiddenSubmissions::MemoryStorage.new),
    random_source:GameRoomRandom::SequenceSource.new([1]*128))
  events = []
  rounds = judge_mode == 'master' ? 5 : 10
  final = nil
  rounds.times do |index|
    judge = judge_mode == 'master' ? 'Alice' : players.fetch(index % 2)
    final = play_unique_round(game, session, repo, events, context, owner:'Alice', judge:judge, answerer:(players - [judge]).first)
  end
  assert(final.state[:round] == rounds && final.accepted_events == events, 'Each real round must finish cleanly')
  before = game.replay(session, events[0...-1], repo)
  (players + ['Observer']).each do |viewer|
    speech = FinalEventTranscript.read(game, repo, session, before, final, viewer)
    if tie_mode == 'extra_cycle'
      assert(!final.finished? && speech.last == 'The lead is tied. Another complete judge cycle will be played.',
        'All players tied, so there is no outside judge to promise')
    else
      expected = judge_mode == 'master' ? 'Bob won the game with 10 points.' : 'Shared victory: Alice, Bob, 10 points.'
      assert(final.finished? && speech.last == expected, 'The definitive result must follow scoring')
      assert(speech.grep(/won the game|shared victory/i) == [expected], 'The winner was announced twice')
      assert(speech.any? { |s| s.start_with?('Scores:') } && final.history.count { |h| h.kind == :result } == 1,
        'Do not strip standings from speech or the result from history')
    end
    assert(speech.none? { |s| s.include?('final judge cycle has begun') }, 'The decisive round promised a nonexistent next cycle')
  end
  if tie_mode == 'extra_cycle'
    assert(final.state[:tie_break_players] == players && final.state[:final_end_round] == rounds + 2,
      'A two-person rotating tie must give each person another turn to judge')
  end
end
puts 'PASS Categories: fixed judge, rotating shared win, full-cycle tie, standings and one result for every viewer'
