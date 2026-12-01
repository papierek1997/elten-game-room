require_relative '../../support/cat_head_tail'

players = %w[Alice Bob Carol]
repo = CatHeadTailRepository.new(players)
repo.define_singleton_method(:replay_authentication_identity) { :original_seats }
session = {'options'=>JSON.generate('score_limit'=>1000)}
rows = []
240.times do |turn|
  who = players.fetch(turn % players.size)
  rows << cht_event(rows.size+1,who,'roll',3)
  rows << cht_event(rows.size+1,who,'bank')
end
rows << cht_event(rows.size+1,'Bob','roll',8) # wrong turn and missing tail
prefix = GameRoomSnapshot::EventLog.from_owned(rows)
appended = GameRoomSnapshot::EventLog.from_owned(prefix + [cht_event(rows.size+1,'Alice','roll','8|plus')], previous:prefix)
game = GameRoomGames::CatHeadTail.new
before = game.replay(session,prefix,repo)
assert(before.accepted_events.size == 480 && before.state[:scores] == players.to_h { |p| [p,240] },
  'Invalid row affected the bank or the next turn')
applications = 0
watch = TracePoint.new(:call) { |t| applications+=1 if t.self.equal?(game) && [:apply_bank,:apply_roll].include?(t.method_id) }
warm = watch.enable { game.replay(session,appended,repo) }
cold = GameRoomGames::CatHeadTail.new.replay(session,Array.new(appended),repo)
assert(warm==cold && warm.state[:turn_points]==8 && warm.history.last.kind==:cat_plus, 'Last tail or order diverged from cold reconstruction')
assert(applications==1, "One new roll reapplied #{applications} turns")
watch.enable { game.replay(session,appended,repo) }
assert(applications==1, 'Reading the same table applied moves again')
assert(game.describe_event(appended.last,repo,warm,'Carol') == [warm.history.last.text], 'Spectator lost the latest tail')
changed=appended.dup
changed[0]=changed.first.merge('actor'=>'Carol')
rerun=game.replay(session,GameRoomSnapshot::EventLog.from_owned(changed,previous:appended),repo)
assert(rerun.state[:scores]=={'Alice'=>237,'Bob'=>240,'Carol'=>240} && rerun.accepted_events.size==480,
  'Earlier replaced row retained credit from a player out of turn')
puts 'PASS authenticated Cat, head, tail: one appended roll, cold equivalence and older correction'
