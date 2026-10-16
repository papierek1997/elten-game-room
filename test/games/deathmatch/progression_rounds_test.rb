require_relative '../../support/deathmatch_lms'
require_relative '../../../lib/deathmatch/progression'

class DeathmatchRoundRewardSink
  attr_reader :rows
  def initialize; @rows = []; end
  def profile(_); {main: {level: 1}}; end
  def request_profiles(*, **); end
  def record(rows); @rows.concat(rows); true; end
end

def ranked_round_harness(options)
  h = DeathmatchLMSTest::Harness.new(options: options)
  h.clients.each_value do |client|
    client.instance_variable_set(:@progression, DeathmatchRoundRewardSink.new)
    client.instance_variable_set(:@private_table, true)
  end
  h.refresh
  h
end

$game_room_test_user = 'Alice'
h = ranked_round_harness('mode' => 'deathmatch', 'frag_limit' => 10)
begin
  10.times do |index|
    h.hit(0, 1)
    h.respawn(1) unless index == 9
  end
  h.advance(10)
  rounds = h.replay.state[:rewards].select { |row| row['kind'] == 'round' }
  assert(h.replay.finished? && rounds.map { |row| row['account'] }.sort == %w[alice bob], 'Completed match did not record each human once')
  assert(rounds.all? { |row| JSON.parse(row['payload'])['base'] == 0 }, 'Round invented extra XP')
  h.refresh
  assert(h.replay.state[:rewards].select { |row| row['kind'] == 'round' } == rounds, 'Refresh duplicated completion')
ensure
  h.close
end

h = ranked_round_harness('mode' => 'lms', 'round_limit' => 5)
begin
  h.end_round
  first = h.replay.state[:rewards].select { |row| row['kind'] == 'round' }
  assert(first.length == 2 && !h.replay.finished?, 'First LMS round was omitted')
  (2..5).each do |number|
    h.until_state('Next LMS round did not start', count: 500) { h.replay.state[:round] == number }
    h.end_round
  end
  rounds = h.replay.state[:rewards].select { |row| row['kind'] == 'round' }
  assert(h.replay.finished? && rounds.length == 10 && rounds.map { |row| row['event_key'] }.uniq.length == 10, 'LMS rounds not counted independently')
  h.assert_agreement
ensure
  h.close
end

# Capture the reward roster at the actual kill, not at a later write retry.
h = ranked_round_harness('mode' => 'deathmatch', 'frag_limit' => 0)
begin
  h.hit(0, 1, execute: false)
  host = h.clients.fetch('Alice')
  kill = host.instance_variable_get(:@pending_kills).first
  assert(kill && GameRoomDeathmatch::RewardEvent.decode(kill[:reward_value])[3], 'Ranked kill was not captured immediately')
  replay = host.instance_variable_get(:@replay)
  old_revision = replay.state[:seat_revision]
  replay.state[:seat_revision] += 1
  assert(GameRoomDeathmatch::RewardEvent.decode(host.send(:progression_kill, kill))[3].nil?, 'Stale pending kill reassigned XP after roster change')
  replay.state[:seat_revision] = old_revision
ensure
  h.close
end
puts 'PASS immutable match/LMS completion rows, refresh, no extra XP and stale pending-kill roster'
