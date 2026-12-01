require_relative '../../support/private_card_games'
require_relative '../../../games/makao'
require_relative '../../../lib/game_sounds'

# Deliberately deal ten cards to each of five seats from a single deck.
# One card remains in the stock, so two real draws straddle its exhaustion.
users = %w[Alice Bob Carol Dave Eve]
game = GameRoomGames::Makao.new
options = game.table_creation_options('profile'=>'custom','hand_size'=>10,'jokers'=>false,
  'allow_playable_draw'=>true,'draw_responses'=>false,'thinking_time'=>120)
h = NativeRoomHarness.new(game:game, users:users, options:options)
h.start
h.view('Alice').next_random_values = [1] * 16
context = GameRoomGames::ActionContext.new(random_source:GameRoomRandom::SeededSource.new(7),
  server_random:true, table_owner:'Alice', now:1_800_000_000)
host = users.first
repo = h.repositories.fetch(host)
initial = h.replay(host)
h.submit(host, game.automatic_action(initial,host,context:context), context:context, replay:initial)
reader = GameRoomGames::Makao.new
snapshot = repo.snapshot_for(h.session, read_only:true)
reader.replay(snapshot.session,snapshot.events,repo)
observed = []
2.times do
  before = h.replay(host)
  actor = before.current_player
  own = h.replay(actor)
  choice = {'kind'=>'command','action'=>'draw'}
  checks = 0
  enforce_budget = TracePoint.new(:call) { |e| checks += 1 if e.self.equal?(game) && e.method_id == :validate_packet }
  status, = enforce_budget.enable { game.action_for(choice,own,actor,context:context) }
  assert(status == :ok && checks.zero?, 'Drawing a card enumerated plays or rejected its owner')
  h.submit(actor,choice,context:context,replay:own)
  snap = repo.snapshot_for(h.session, read_only:true)
  calls = 0
  trace = TracePoint.new(:call) { |e| calls += 1 if e.self.equal?(reader) && e.method_id == :reduce_event }
  after = trace.enable { reader.replay(snap.session,snap.events,repo) }
  assert(calls == 1, 'A new native draw replayed earlier rows')
  trace.enable { reader.replay(snap.session,snap.events,repo) }
  assert(calls == 1, 'Reading the same revision reduced old actions again')
  cold = GameRoomGames::Makao.new.replay(snap.session,snap.events.to_a,repo)
  assert(cold.state == after.state && cold.history == after.history && cold.accepted_events == after.accepted_events,
    'Cached timed events lost their authenticated identity or diverged from a fresh read')
  last = snap.events.last
  delta = after.state[:hands][actor].size - before.state[:hands][actor].size
  observed << delta
  cues = (users+['Outside']).map do |viewer|
    GameRoomSounds.event_cue(game:game,event:last,before_replay:before,after_replay:after,repository:repo,viewer:viewer)
  end
  assert(cues.all? { |cue| delta.zero? ? cue.nil? : cue == 'draw' }, 'Cue disagreed with the actual hand')
  line = after.history.last
  assert(last['action'] == 'draw' && line.event_id == repo.event_id(last) && line.kind == (delta.zero? ? :no_draw : :draw),
    'Accepted history did not describe the actual timed draw')
end
assert(observed == [1,0], 'The test did not reach both stock boundaries')
puts 'PASS authenticated timed Makao, incremental replay and ordinary draw/empty stock cues'
