require_relative '../support/assertions'
require_relative '../../lib/game_repository'
require_relative '../../lib/game_replay_cache'
include GameRoomTest::Assertions

class PublicReplayRepository < GameRepository
  attr_accessor :reads

  def actor_of(row, session = nil)
    self.reads = reads.to_i + 1
    super
  end
end

cache = GameRoomReplayCache.new
repo = PublicReplayRepository.new(nil, transport: Object.new)
session = {'__id'=>42, 'table_id'=>900, '__players'=>%w[Alice Bob], '__game_revision'=>1}
row = ->(id, value) { {'id'=>id, 'actor'=>'Alice', '__insertion_user'=>'Alice', 'value'=>value} }
rows = (1..5).map { |i| row.call(i, i.to_s) }
log = ->(items, previous=nil) { GameRoomSnapshot::Log.from_owned(items, previous: previous) }
read = lambda do |s, items, r=repo, locale=:en, model_size=0|
  r.reads = 0
  input = cache.public_input(s, items, r)
  reduced = 0
  result = cache.reduce(input, context: [model_size], identities: [r, locale]) do |before, count|
    view = before || {players: input.players, values: [], padding: 'x' * model_size}
    input.events.drop(count).each do |event|
      reduced += 1
      view[:values] << [input.event_id(event), input.actor_of(event), event['value'], locale]
    end
    view
  end
  [result, r.reads, reduced]
end

short = log.call(rows.first(3))
four = log.call(rows.first(4), short)
full = log.call(rows, four)
result, checked, reduced = read.call(session, short)
assert_equal([3,3], [checked,reduced])
result[:values].clear
result[:players][1] = 'Carol'
next_revision = session.merge('__game_revision'=>2)
result, checked, reduced = read.call(next_revision, four)
assert_equal([1, 1, 4, %w[Alice Bob]], [checked, reduced, result[:values].size, result[:players]])
assert_equal(3, read.call(next_revision, short).first[:values].size)
assert_equal([1,1], read.call(next_revision, full).drop(1), 'A historical read evicted the longer prefix')
corrected = log.call(rows.map { |r| r['id'] == 2 ? row.call(2, 'corrected') : r })
result, checked, reduced = read.call(next_revision, corrected)
assert_equal([5,5,'corrected'], [checked,reduced,result[:values][1][2]])
other = PublicReplayRepository.new(nil, transport: Object.new)
assert_equal([5,5], read.call(next_revision, corrected, other).drop(1), 'Unrelated repository reused readers')
other.define_singleton_method(:actor_of) { |event, s=nil| super(event,s).upcase }
result, checked, reduced = read.call(next_revision, corrected, other)
assert_equal([5,5,['ALICE']], [checked,reduced,result[:values].map { |v| v[1] }.uniq])
result, checked, reduced = read.call(next_revision, corrected, other, :pl)
assert_equal([0,5,[:pl]], [checked,reduced,result[:values].map(&:last).uniq])
assert_equal([5,5], read.call(next_revision.merge('__players'=>%w[Alice Carol]), corrected, other, :pl).drop(1))

mutable = rows.map(&:dup)
read.call(next_revision, mutable)
mutable.first['value'] = 'edited'
result, checked, reduced = read.call(next_revision, mutable)
assert_equal([5,5,'edited'], [checked,reduced,result[:values].first[2]])

# One extra native move must not compare every old row in Ruby a second time
# after its producer has already proved that it appended to this exact log.
native = GameRoomSnapshot::EventLog
prior = native.from_owned((1..512).map { |i| row.call(i, i.to_s) })
read.call(session, prior)
tail = native.append_owned(prior, [row.call(514, 'next')])
comparisons = 0
probe = TracePoint.new(:c_call) do |e|
  comparisons += 1 if e.method_id == :equal? && e.path.end_with?('game_replay_cache.rb')
end
result, checked, reduced = probe.enable { read.call(session, tail) }
assert_equal([1,1,'next'], [checked, reduced, result[:values].last[2]])
assert(comparisons < 20, "Direct append compared old rows: #{comparisons}")
unowned = prior.dup
ours = row.call(1, 'caller')
unowned[0] = ours
unowned.freeze
result, = read.call(session, unowned)
assert_equal('caller', result[:values].first[2])
assert(!ours.frozen?, 'A shallow-frozen copy caused the reader to freeze caller data')
ours['value'] = 'caller changed'
assert_equal('caller changed', read.call(session, unowned).first[:values].first[2])

# Oversized inputs still play; they must not pin the source log, session or
# checkpoint behind this single cache. A size guard must not rely on timing.
limit = GameRoomReplayCache::MAX_BYTES
large_row = log.call([row.call(1, '1').merge('large_annotation'=>'x' * (limit+1))])
[[session, large_row, 0], [session.merge('annotation'=>'x' * (limit+1)), short, 0], [session, short, limit]].each do |s, log_value, model_size|
  cache = GameRoomReplayCache.new
  previous = read.call(s, log_value, repo, :en, model_size).first
  result, checked, reduced = read.call(s, log_value, repo, :en, model_size)
  assert_equal(previous, result)
  assert_equal(log_value.size, checked, 'An oversized input remained cached')
  assert_equal([0,log_value.size], [cache.retained_bytes, reduced]) if model_size.positive?
end
puts 'PASS authenticated public append, snapshots, changed actor/roster/locale, mutable and oversized input'
