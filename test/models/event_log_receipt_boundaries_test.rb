require_relative '../support/session_runner'

log = GameRoomSnapshot::EventLog
receipt = GameRoomSessionContracts::ActionReceipt
repo = GameRepository.allocate
row = ->(id,seq) { {'__id'=>id, 'id'=>id, 'sequence'=>seq, 'move_id'=>"move-#{id}"} }
first,second,third = [row.call(5,15),row.call(9,7),row.call(12,9)]
a = log.from_owned([first,second])
b = log.from_owned([first,second,third],previous:a)
assert(repo.events_revision(b)==[3,12] && repo.next_sequence({},b)==16,
  'The maximum sequence need not belong to the last row')
assert([a,b,Marshal.load(Marshal.dump(b))].all? { |s| repo.native_event_log?(s) }, 'Missing certificate for genuinely ordered sealed data')
assert(!repo.native_event_log?(b.dup.reverse!.freeze), 'A reordered shallow copy retained an index')
assert(receipt.confirmed_input(b,[second],repo).equal?(b) && receipt.accepted?(b,[first,third],repo),
  'Interleaved and multi-command receipts failed')
assert(!receipt.accepted?(b,[second.merge('move_id'=>'other')],repo), 'A different move with the same numeric ID was acknowledged')
late = row.call(13,10)
assert(receipt.confirmed_input(b,[late],repo)==[first,second,third,late] && !receipt.accepted?(b,[late],repo),
  'A missing input was confused with an accepted one')
bad = log.from_owned([third,first,second,second.dup],previous:b)
assert(!repo.native_event_log?(bad) && receipt.confirmed_input(bad,[second],repo)==[first,second,third],
  'Unordered or duplicate raw rows bypassed normalization')
other = repo.dup
other.define_singleton_method(:event_id) { |r| -r.fetch('id') }
assert(!other.native_event_log?(b) && other.events_revision(b)==[3,-5], 'A different ID interpreter used the native index')
assert(receipt.confirmed_input(b,[second],other)==[third,second,first], 'Fallback did not keep repository ordering')
assert(receipt.accepted?([second].freeze,[second.dup],other) && !receipt.accepted?([first],[second],other),
  'Fallback no longer tests which command was accepted')
g = GameRoomBots::TurnController.new
done = false
g.observe(session_id:1,events:[],verified:true) { done=true; [] }
assert(!done, 'An idle bot reread the entire persisted game during a human turn')
open_attempt = ->(id) do
  lease = g.acquire(session_id:id,actor:'Bot',revision:[1,1])
  assert(lease && g.submitting(lease,events:[]) && g.submitted(lease,event_ids:[12]), 'No current attempt')
end
open_attempt.call(1)
stale_observation = g.observe(session_id:1,events:[],verified:true) do
  # A newer session can legitimately reuse the same numeric row ID.
  g.observe(session_id:2,events:[],confirmed_event_ids:[])
  open_attempt.call(2)
  [12]
end
assert(stale_observation==:waiting_for_confirmation && g.waiting_for_confirmation?,
  'A late confirmation read for the first session discharged the newer attempt')
assert(g.observe(session_id:2,events:[]) { [12] } == :confirmed,
  'The new attempt lost its own genuine confirmation')
confirmed = ->(source, **scope) do
  repo.define_singleton_method(:events_for) { |_, read_only:| raise 'unconfirmed read' unless read_only; source }
  repo.confirmed_event_ids({}, **scope)
end
assert(confirmed.call(b, only: [9,11]) == [9], 'Sparse receipt gaps were confirmed as present')
assert(confirmed.call(b, after: 5) == [9,12] && confirmed.call(b, after: 12).empty?,
  'Uncertain writes must only consider the confirmed suffix after the original revision')
assert(confirmed.call(bad, only: [5,99]).sort == [5] && confirmed.call(bad, after: 10) == [12],
  'Unordered logs must still use repository ID semantics')
[20, 2048].each do |length|
  series = log.from_owned((1..length).map { |i| row.call(i,i) })
  reads = 0
  trace = TracePoint.new(:call) { |ev| reads += 1 if ev.method_id == :event_id && ev.self.equal?(repo) }
  trace.enable do
    assert(confirmed.call(series, only: [length - 1, length + 1]) == [length - 1], 'Known accepted ID or gap misclassified')
    assert(confirmed.call(series, after: length - 2) == [length - 1, length], 'Unknown-write suffix lost')
  end
  assert(reads <= 2, "Two relevant rows scanned #{reads} historical IDs in a log of #{length}")
end
puts 'PASS immutable receipt ordering, last sequence, standalone copies, alternate ID semantics, interleaved acceptance and idle bots'
