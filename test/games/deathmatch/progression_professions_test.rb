require_relative '../../support/deathmatch_lms'
require_relative '../../../lib/deathmatch/progression'

class DeathmatchLevelProfiles
  attr_reader :levels
  def initialize
    @levels = {'alice' => 24, 'bob' => 1}
  end
  def profile(name)
    level = @levels[name.downcase]
    {main: {level: level}} if level
  end
  def request_profiles(*, **); end
  def record(_); true; end
end

$game_room_test_user = 'Alice'
h = DeathmatchLMSTest::Harness.new(options: {'deathmatch_professions' => 1})
begin
  profiles = DeathmatchLevelProfiles.new
  h.clients.each_value { |client| client.instance_variable_set(:@progression, profiles) }
  h.refresh
  h.advance(60)
  host, guest = h.clients.values_at('Alice', 'Bob')
  assert(!h.surfaces['Alice'].on_deathmatch_command.call('profession', 'berserker'), 'Level 24 unlocked Berserker')
  assert(!h.surfaces['Bob'].on_deathmatch_command.call('profession', 'partisan'), 'Level 1 unlocked Partisan')
  # Bypassing the chooser must not bypass the host-side cached-level check.
  body = {'action' => 'profession', 'g' => guest.instance_variable_get(:@generation),
    'r' => guest.instance_variable_get(:@roster), 'entry' => 0, 'profession' => 'mercenary'}
  guest.send(:emit_event, body)
  h.advance(10)
  assert(h.replay.state[:professions] == [nil, nil], 'Host accepted a locked remote profession')
  profiles.levels['alice'] = 25
  assert(h.surfaces['Alice'].on_deathmatch_command.call('profession', 'berserker'), 'Level 25 cannot choose Berserker')
  profiles.levels.delete('bob')
  assert(h.surfaces['Bob'].on_deathmatch_command.call('profession', 'soldier'), 'Missing XP data prevents basic play')
  h.advance(80)
  assert(h.replay.state[:professions] == %w[berserker soldier], 'Eligible profession choice did not commit')
  h.assert_agreement
  [49, 50, 74, 75].each do |level|
    profiles.levels['bob'] = level
    assert(!!guest.send(:profession_unlocked?, 1, 'partisan') == (level >= 50), 'Partisan boundary is wrong')
    assert(!!host.send(:profession_unlocked?, 1, 'mercenary') == (level >= 75), 'Mercenary boundary is wrong')
  end
  puts 'PASS level gates, level boundaries, missing profile, forged remote choice and native accepted replay'
ensure
  h.close
end
