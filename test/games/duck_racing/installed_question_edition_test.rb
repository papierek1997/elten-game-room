require_relative '../../support/duck_game_adapter'

include GameRoomTest::Assertions
logic = GameRoomDuckRacing
h = DuckGameAdapterTest::Harness.new(kind: 'quiz', count: 3,
  options: {'question_language'=>'en', 'question_sets'=>['quiz.general']})
def quiz_edition(size)
  registry = GameRoomContent::Registry.new
  registry.register_language(GameRoomContent::LanguageProfile.new(id:'en',label:'English',
    alphabet:('a'..'z').to_a,normalizer:->(s){ s.downcase }))
  questions = (1..size).map do |n|
    {'id'=>"t#{n}",'category'=>'Arithmetic','prompt'=>"What is #{n} plus one?",
      'correct'=>(n+1).to_s, 'wrong'=>[n,n+2,n+3].map(&:to_s)}
  end
  registry.register_pack(GameRoomContent::Pack.new(id:'quiz.general.en',set_id:'quiz.general',
    kind:'quiz',language_id:'en',version:size,title:'General',game_ids:['quiz'],data:{'questions'=>questions}))
  GameRoomDuckRacing::Resources.prepare({'question_language'=>'en','question_sets'=>['quiz.general']},registry:registry)
end
original, later = quiz_edition(1), quiz_edition(5)
h.game.instance_variable_set(:@prepared_resources, original)
h.instance_variable_set(:@resources, original)
challenge = h.open_round(group: false)
h.begin_round
answer = original[:questions].draw(seed:challenge[:seed])[:correct_index]
other = later[:questions].draw(seed:challenge[:seed])[:correct_index]
assert(answer != other, 'Control editions must disagree about the right answer')
choices = {0=>answer, 1=>other}
choices.each do |seat, choice|
  trace = logic::ChallengeTrace.new(challenge,seat:seat,resources:original,compact:true)
  assert(trace.submit({kind: :answer,value:choice,press_id:1},at:102+seat))
  h.accept({'action'=>'submit_trace','challenge'=>challenge[:id],'trace'=>trace.snapshot},actor:h.players.fetch(seat))
end
choices.each_key do |seat|
  actor = h.players[seat]
  record = logic::PrivateRound.recover(h.replay.state[:round][:private],seat:seat,user:actor,vault:h.vault(actor))
  record.reveal_pages.each { |page| h.accept({'action'=>'reveal','challenge'=>challenge[:id],'page'=>page},actor:actor) }
end
points = ->(v){ v.state[:race][:racers].values.map { |r| r[:feathers] } }
good = h.replay
assert_equal([22,18,18],points.call(good))
assert_equal(nil,good.state[:round])
game = GameRoomGames::DuckRacing.new(resources:later)
absent = GameRoomGames::DuckRacing.new
empty_registry = GameRoomContent::Registry.new
absent.define_singleton_method(:content_registry) { empty_registry }
accepted_options = JSON.parse(h.session['options'])
assert_equal('en',absent.normalize_options(accepted_options)['question_language'])
assert(absent.validation_error(accepted_options), 'A new table accepted a missing set')
assert_equal(nil,absent.validation_error(accepted_options,player_count:3,recorded:true))
assert(absent.validation_error(accepted_options.merge('question_sets'=>['bad set!']),recorded:true))
assert(absent.validation_error(accepted_options.merge('challenges'=>['made-up']),recorded:true))
base_rows = h.events.dup
[game, absent].each do |copy|
  v = copy.replay(h.session,h.events,h.repository)
  assert_equal([18,18,18],points.call(v),'Another installed edition awarded feathers for a different question')
  assert_equal(nil,v.state[:last_resolution])
  assert_equal(:unverified_quiz,v.state[:round][:phase])
  assert_equal(h.events,v.accepted_events,'A valid disclosure was lost')
  assert_equal([],copy.active_actors(v))
  assert_equal(nil,copy.automatic_action(v,'Alice',context:h.context('Alice')))
  assert_equal(false,copy.automatic_action_due?(v,'Alice',context:h.context('Alice')))
  assert_equal(nil,copy.participant_scores(v))
  assert_equal([],copy.custom_game_shortcuts(v,'Watcher'))
  assert(!copy.surface_spec(v,'Watcher').zones.first.header.empty?)
  assert_equal(copy.save_game_error(v),copy.surface_spec(v,'Watcher').zones.first.header)
end
h.reach_save_boundary
archive, row = h.archive
saved = archive.fetch(row['id'])
bytes = Marshal.dump(saved)
[game, absent].each do |copy|
  error = assert_raises(ArgumentError) { archive.restored_data(saved,game:copy,table_id:15) }
  assert_equal(copy.save_game_error(copy.replay(h.session,h.events,h.repository)),error.message)
end
assert_equal(bytes,Marshal.dump(saved),'Unusable edition damaged the original archive')
assert(archive.restored_data(saved,game:h.game,table_id:15)[:events].any?)
game.instance_variable_set(:@prepared_resources,original)
assert_equal(points.call(good),points.call(game.replay(h.session,base_rows,h.repository)),
  'Reinstalling the matching set failed to recover the score from the same accepted disclosures')
numeric = DuckGameAdapterTest::Harness.new(kind:'copy_number',count:3,options:accepted_options.merge('challenges'=>['copy_number']))
numeric.open_round(group:false)
numeric.begin_round
challenge_id = numeric.replay.state[:round][:challenge][:id]
numeric.accept({'action'=>'submit_trace','challenge'=>challenge_id,'trace'=>numeric.private_traces.fetch(0)},actor:'Alice')
numeric.reach_save_boundary
archive, saved = numeric.archive
normal = archive.restored_data(saved,game:numeric.game,table_id:16)
assert_equal(normal[:events],archive.restored_data(saved,game:absent,table_id:16)[:events])
assert_equal(points.call(numeric.replay),points.call(absent.replay(numeric.session,numeric.events,numeric.repository)))
puts 'PASS Duck quiz: two installed editions, absent set, original restore and scores'
