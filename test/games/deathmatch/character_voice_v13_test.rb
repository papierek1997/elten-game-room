require 'json'
require_relative '../../../lib/deathmatch/preferences'
require_relative '../../../lib/deathmatch/character_voices'

def assert(value, message); raise message unless value; end
voices = GameRoomDeathmatch::CharacterVoices
preferences = GameRoomDeathmatch::Preferences
assert(voices::BY_PROFESSION.keys == GameRoomDeathmatch::Professions::IDS, 'Profession coverage differs')
assert(voices::BY_PROFESSION.values.map(&:length) == [4, 2, 2, 2], 'The soldier must have the largest voice set')
assert(voices::BY_PROFESSION.values.flatten.uniq.length == 10, 'Voice sets overlap')
assert(voices.default('soldier') == 'player', 'Existing player default changed')
[nil, [], true, {'soldier' => 'ai7', 'berserker' => 1, 'partisan' => '../bad'}].each do |value|
  assert(preferences.normalize('character_voices' => value)['character_voices'] == voices.normalize(nil), 'Invalid preferences did not default')
end
selected = voices::BY_PROFESSION.transform_values(&:last)
normalized = preferences.normalize('character_voices' => selected, 'echo' => false, 'weapon_name_voice' => 'speech')
assert(normalized['character_voices'] == selected && normalized['echo'] == false, 'Voice preferences lost settings')
assert(preferences.normalize(JSON.parse(JSON.generate(normalized))) == normalized, 'JSON persistence changed voices')
normalized['character_voices']['soldier'] = 'player'
assert(selected['soldier'] == 'radio5', 'Normalization shared mutable preferences')
voices::BY_PROFESSION.each do |profession, ids|
  ids.each do |id|
    pain = (0..2).map { |n| voices.asset(profession, id, 'hit', n) }
    death = (0..1).map { |n| voices.asset(profession, id, 'death', n) }
    assert(pain.uniq.length == 3 && death.uniq.length == 2, 'Variant rotation is incomplete')
    assert(pain == (0..2).map { |n| voices.asset(profession, id, 'arrow_damage', n) }, 'Arrow damage differs from pain')
    assert(voices.asset(profession, id, 'knife_hit', 0).nil?, 'Knife hit became a voice')
  end
end
20.times do |seed|
  assigned = voices.assign(%w[soldier soldier soldier soldier], [false, true, true, true], {0 => 'player'}, seed: seed)
  assert(assigned[0] == 'player' && assigned.uniq.length == 4, 'Bot repeated an available human voice')
  assert(assigned.tally.values.max - assigned.tally.values.min <= 1, 'Exhausted voices are not balanced')
  assert(voices.assign(%w[soldier soldier soldier soldier], [false, true, true, true], {0 => 'player'}, seed: seed) == assigned, 'Bot choices are not deterministic')
end
results = (0...20).map { |seed| voices.assign(%w[soldier soldier], [true, true], {}, seed: seed) }
assert(results.uniq.length > 2 && results.all? { |ids| ids.uniq.length == 2 }, 'Bots are not seeded/random/distinct')
puts 'PASS character voices: disjoint sets, normalized independent preferences, JSON persistence, variants and seeded distinct bots'
