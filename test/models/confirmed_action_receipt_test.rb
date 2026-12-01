require_relative '../support/session_runner'
require_relative '../../games/war'

g = GameRoomGames::War.new
players = %w[Alice Bob]
h = NativeRoomHarness.new(game:g, users:players, options:g.normalize_options('deck'=>'full','battle_limit'=>300))
h.start
ctx = GameRoomGames::ActionContext.new(random_source:GameRoomRandom::SeededSource.new(29), server_random:true)
h.view('Alice').next_random_values = [1]*16
h.submit('Alice',{'action'=>'deal'},context:ctx)
40.times do
  view = h.replay('Alice')
  h.submit(view.current_player,{'action'=>'play'},context:ctx,replay:view)
end
who = h.replay('Alice').current_player
runner = runner_for(h,who)
begin
  step(h,runner,who)
  repo = h.repositories.fetch(who)
  snapshot = runner.presentation_snapshot
  displayed = snapshot.replay
  runner.publish_view(session:snapshot.session,replay:displayed,busy:false,context:ctx)
  calls = id_reads = 0
  meter = TracePoint.new(:call) do |t|
    calls += 1 if t.method_id == :apply_replay_event && t.defined_class == GameRoomGames::War
    id_reads += 1 if t.method_id == :event_id && t.self.equal?(repo)
  end
  result = meter.enable do
    h.as(who) { runner.submit(session:snapshot.session,replay:displayed,selection:{'action'=>'play'},actor:who) }
  end
  assert(result.first == :ok && result.last == h.events(who).last(1), 'Wrong receipt for ordinary play')
  assert(calls == 1, "Confirming one new play reapplied #{calls} War rules")
  assert(id_reads <= 6, "Confirming one visible move scanned #{id_reads} event IDs")
ensure
  runner.close
end
puts 'PASS an ordinary human input confirms its own stored and accepted event without re-running earlier battles'
