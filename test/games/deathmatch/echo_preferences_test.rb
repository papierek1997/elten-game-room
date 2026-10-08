require 'json'
require_relative '../../../lib/deathmatch/preferences'

def assert(value, message)
  raise message unless value
end

preferences = GameRoomDeathmatch::Preferences
defaults = preferences.normalize({})
assert(defaults['echo'] == true, 'Missing echo preference must default to true')
assert(defaults['echo_strength'] == 6, 'Missing echo strength must default to 6 dB')

[nil, false, [], 'invalid'].each do |value|
  assert(preferences.normalize(value) == defaults, "Invalid preferences #{value.inspect} changed defaults")
end
[true, false].product([0, 3, 6, 9, 12]).each do |echo, strength|
  result = preferences.normalize('echo' => echo, 'echo_strength' => strength)
  assert(result['echo'] == echo && result['echo_strength'] == strength, 'Valid echo preferences were not preserved')
end
[nil, 0, 1, 'true', 'false', [], {}].each do |value|
  assert(preferences.normalize('echo' => value)['echo'] == true, "Invalid echo value #{value.inspect} did not default to true")
end
[nil, true, false, '6', '3', -3, 1, 15, 0.0, 3.0, 12.0, [], {}].each do |value|
  assert(preferences.normalize('echo_strength' => value)['echo_strength'] == 6, "Invalid strength #{value.inspect} did not default to 6 dB")
end
puts 'PASS echo preference defaults, booleans, all five strengths and invalid values'

v7 = {'weapon_name_voice' => 'speech', 'keys' => preferences.default_keys}
v7['keys']['forward'] = [0x54]
v7['keys']['backward'] = []
before = Marshal.dump(v7)
loaded = preferences.normalize(JSON.parse(JSON.generate(v7)))
assert(loaded.reject { |key, _| %w[echo echo_strength character_voices aim_assist match_log].include?(key) } == v7, 'Loading v7 preferences changed existing settings')
assert(loaded['echo'] == true && loaded['echo_strength'] == 6, 'Loading v7 preferences did not supply echo defaults')
assert(Marshal.dump(v7) == before, 'Normalization mutated the stored v7 hash')
loaded['echo'], loaded['echo_strength'] = false, 12
assert(preferences.normalize(JSON.parse(JSON.generate(loaded))) == loaded, 'Echo preferences did not survive a JSON round-trip')
assert(preferences.normalize(loaded) == loaded, 'Preference normalization is not idempotent')
loaded['keys']['forward'] << 0x59
assert(Marshal.dump(v7) == before, 'Normalized preferences share mutable keys with the stored v7 hash')
puts 'PASS v7 settings preserved, independent normalized keys and JSON round-trip'
