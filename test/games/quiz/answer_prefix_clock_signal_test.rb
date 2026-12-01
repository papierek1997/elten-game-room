require_relative '../../support/quiz_party_review_regressions'

fixture = QuizReviewFixture.new(%w[Alice Bob])
h = fixture.h
repo = h.repositories.fetch('Alice')
game = GameRoomGames::QuizParty.new
read = lambda do |session, events|
  count = 0
  trace = TracePoint.new(:call) { |t| count += 1 if t.self.equal?(game) }
  value = trace.enable(target: game.method(:apply_replay_event)) { game.replay(session, events, repo) }
  cold = GameRoomGames::QuizParty.new.replay(session, events.to_a.dup, repo)
  assert_equal(cold.to_h, value.to_h)
  count
end
before = repo.snapshot_for(h.session, read_only: true)
assert_equal(before.events.size, read.call(before.session, before.events))
plan = fixture.plan('Alice')
h.write('Alice', plan.events)
after = repo.snapshot_for(h.session, read_only: true)
assert_equal('answer_commit', after.events.last['action'])
assert_equal(before.events.size+1, after.events.size)
signal = after.session.merge('__clock_revision'=>after.session.fetch('__clock_revision') + 1)
assert_equal(1, read.call(signal, after.events))
assert_equal(0, read.call(signal, after.events))

# Conversely, a genuine correction at the same sequence/ID must invalidate
# the old result, even if the notification counter has not been bumped again.
changed = after.events.to_a.dup
at = changed.index { |e| e['action'] == 'question' }
assert(at, 'No question timestamp in the ordinary fixture')
changed[at] = changed[at].merge('created_at'=>changed[at].fetch('created_at') + 1)
corrected = GameRoomSnapshot::EventLog.from_owned(changed)
assert_equal(corrected.size, read.call(signal, corrected))
epoch = signal.merge('__server_started_at'=>signal.fetch('__server_started_at')+1)
assert_equal(corrected.size, read.call(epoch, corrected))
puts 'PASS authenticated Quiz answer: one new commitment, unchanged signal, real historical correction and changed game epoch'
