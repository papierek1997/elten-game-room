require_relative '../../support/scientific_war_control'
f = ScientificWarControlFixture.new(bots:0,watcher:true)
renderer = GameRoomGames::ScientificWar.new
repo = f.repositories.fetch('Alice')
actors = %w[Alice Bob]
snapshot = -> { f.as('Alice') { repo.snapshot_for(f.session,read_only:true) } }
input = ->(user,&filter) do
  action = f.game.legal_actions(f.replay(user),user,context:f.context(user)).find(&filter)
  raise "No legal choice for #{user}" unless action
  f.act(user,user,action)
end
input.call('Alice'){ |a| a['card']=='8H1' }
input.call('Bob'){ |a| a['card']=='2S1' }
actors.each { |p| input.call(p){ |a| a['action']=='reveal' } }
start = snapshot.call
renderer.replay(start.session,start.events,repo)
input.call('Alice'){ |a| a['action']=='swap' }
last = snapshot.call
rules = %i[apply_commit apply_reveal apply_spy_play apply_swap]
calls = 0
trace = TracePoint.new(:call){ |t| calls += 1 if t.self.equal?(renderer) && rules.include?(t.method_id) }
warm = trace.enable { renderer.replay(last.session,last.events,repo) }
raise "One new swap recalculated #{calls} decisions" unless calls == 1
cold = GameRoomGames::ScientificWar.new.replay(last.session,last.events.to_a,repo)
raise 'Cached public model differs from full log' unless [cold.state,cold.history,cold.accepted_events]==[warm.state,warm.history,warm.accepted_events]
event = warm.accepted_events.last
renderer.define_singleton_method(:history_entries_for_display){ |*| raise 'One event requested the entire private history' }
raise 'Lost private swap' unless renderer.describe_event(event,repo,warm,'Alice').one?
%w[Bob Watcher].each { |p| raise 'Swap leaked' unless renderer.describe_event(event,repo,warm,p).empty? }
calls = 0
trace.enable { renderer.replay(last.session,last.events,repo) }
raise 'Unchanged immutable snapshot repeated game decisions' unless calls.zero?
puts 'PASS authenticated Scientific War suffix and repeat; actor-only swap and identical cold proof/history'
