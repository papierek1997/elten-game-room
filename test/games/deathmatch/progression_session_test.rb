require_relative '../../support/deathmatch_lms'
require_relative '../../../lib/deathmatch/progression'

class DeathmatchRewardSink
  attr_reader :rows, :requests
  def initialize
    @rows, @requests = [], []
  end
  def profile(_account)
    {main: {level: 1}}
  end
  def request_profiles(accounts, **_)
    @requests << accounts unless accounts.empty?
  end
  def record(rows)
    @rows.concat(rows)
    true
  end
end

$game_room_test_user = 'Alice'
h = DeathmatchLMSTest::Harness.new(users: %w[Alice Bob Carol], options: {'mode' => 'deathmatch', 'frag_limit' => 0})
begin
  sinks = h.clients.to_h do |name, client|
    sink = DeathmatchRewardSink.new
    client.instance_variable_set(:@progression, sink)
    client.instance_variable_set(:@private_table, true)
    [name, sink]
  end
  h.refresh
  h.hit(0, 1)
  h.advance(10)
  rewards = h.replay.state[:rewards]
  assert(rewards.length == 1 && rewards[0]['account'] == 'alice', 'Native kill path lost its beneficiary')
  ledger = GameRoomDeathmatch::ProgressionLedger.new(rewards.map.with_index { |row, i| row.merge('__id' => i + 1) })
  assert(ledger.total == 40_000, 'Private kill did not yield four XP')
  assert(sinks['Alice'].rows == rewards && sinks['Bob'].rows.empty?, 'Client published an unconfirmed or foreign reward')
  h.refresh
  assert(sinks['Alice'].rows == rewards, 'Ordinary refresh resubmitted a confirmed reward')
  h.transfer_to('Bob')
  h.advance(10)
  assert(sinks['Bob'].rows == rewards, 'New host cannot recover previously accepted rewards')

  # An activity proposal identifies the occupancy, not merely the seat number.
  minute = (GameRoomClock.now / 60).floor
  value = h.game.activity_value(h.replay, minute, [1], private_table: true)
  h.clients['Bob'].instance_variable_set(:@pending_activity, value)
  h.leave('Alice')
  assert(h.clients['Bob'].context_data['deathmatch_activity'].nil?, 'Departure retained a stale activity proposal')
  old = h.replay.state[:rewards].dup
  events = h.room.events('Bob') + [h.room.events('Bob').last.merge('__id' => 999, 'action' => 'dm_activity',
    'value' => value, '__insertion_user' => 'Bob', '__authority_user' => 'Bob')]
  replay = h.game.replay(h.room.session, events, h.room.repositories['Bob'])
  assert(replay.state[:rewards] == old, 'Stale activity was credited to a changed roster')
  assert(h.clients['Bob'].engine.activity_credit, 'Two humans lost their activity tracker')
  h.leave('Carol')
  assert(!h.clients['Bob'].engine.activity_credit, 'Bot room retained eligible activity')
  assert(h.replay.state[:rewards] == old, 'Bot replacement rewrote past rewards')
  puts 'PASS progression through native session executor: kill, private rate, refresh, host handover, stale activity and bot replacement'
ensure
  h.close
end
