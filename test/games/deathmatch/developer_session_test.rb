require_relative '../../support/deathmatch_lms'
# No optional tools loaded: an ordinary edition must participate fully in tests.
require_relative '../../../lib/deathmatch/test_progression'
GameRoomClock.define_singleton_method(:now) { Time.utc(2026, 10, 9, 12).to_i }
$developer_mode = true
DeathmatchClientTest::NativeProgram.define_singleton_method(:deathmatch_progression) { raise 'Test match opened real XP service' }
$game_room_test_user = 'Alice'
key = GameRoomDeathmatch::TestMatch::KEY
test_profile = {'main_level' => 1, 'seasonal_level' => 15, 'unlock_professions' => true}
h = DeathmatchLMSTest::Harness.new(options: {'deathmatch_professions' => 1, 'mode' => 'deathmatch', 'frag_limit' => 0, key => test_profile})
begin
  h.clients.each_value { |client| client.bind_table_context(private_table: true) }
  %w[Alice Bob].each do |name|
    assert(h.surfaces[name].on_deathmatch_command.call('profession', 'mercenary'), 'Explicit test unlock rejected')
  end
  h.advance(60)
  assert(h.replay.state[:professions] == %w[mercenary mercenary], 'Test profession not durably accepted')
  assert(h.clients.values.all? { |client| client.send(:progression_description).start_with?('TEST.') }, 'Missing test status')
  h.hit(0, 1)
  assert(!h.replay.state[:rewards].empty? && h.replay.state[:rewards].all? { |row| row['developer_test'] }, 'Test rewards missing marker')
  h.clients.each_value do |client|
    service = client.instance_variable_get(:@progression)
    assert(service.is_a?(GameRoomDeathmatch::TestProgression) && service.profile('Alice')[:total] > 0, 'Rewards not confined to simulator')
  end
  $developer_mode = false
  h.transfer_to('Bob')
  h.assert_agreement
  assert(h.clients['Bob'].instance_variable_get(:@progression).profile('Alice')[:total] ==
    h.clients['Alice'].instance_variable_get(:@progression).profile('Alice')[:total], 'Host transfer changed simulated totals')
  $developer_mode = false
  assert(h.clients['Bob'].send(:profession_unlocked?, 0, 'partisan'), 'Ordinary host lost the shared test profile')
  h.enter('Carol')
  assert(h.clients['Carol'].instance_variable_get(:@progression).profile('Alice')[:total] ==
    h.clients['Bob'].instance_variable_get(:@progression).profile('Alice')[:total], 'Late join lost simulated rewards')
  assert(!defined?(GameRoomDeveloper), 'Test session requires optional tools')
  puts 'PASS two native clients, marked test replay, real kill, isolated rewards, host transfer and runtime mode check'
ensure
  h.close
  DeathmatchClientTest::NativeProgram.singleton_class.remove_method(:deathmatch_progression)
end

$developer_mode = true
h = DeathmatchLMSTest::Harness.new(options: {'deathmatch_professions' => 1, 'mode' => 'deathmatch'})
begin
  h.clients.each_value do |client|
    assert(!client.send(:profession_unlocked?, 0, 'berserker'), 'Missing XP config unlocks a profession')
    assert(client.send(:profession_unlocked?, 0, 'soldier'), 'Missing XP config prevents basic play')
  end
  assert(!h.surfaces['Bob'].on_deathmatch_command.call('profession', 'partisan'), 'Ordinary guest bypassed gate')
  %w[Alice Bob].each { |name| h.surfaces[name].on_deathmatch_command.call('profession', 'soldier') }
  h.advance(40)
  h.hit(0, 1)
  assert(h.replay.state[:professions] == %w[soldier soldier] && h.replay.state[:rewards].empty?, 'Ordinary no-XP play changed')
  puts 'PASS unchanged ordinary no-profile replay stays Soldier-only (entry access is tested separately)'
ensure
  h.close
end
