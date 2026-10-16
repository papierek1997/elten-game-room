require_relative '../../support/deathmatch_lms'
require_relative '../../support/deathmatch_levelled_sessions'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'
$game_room_test_user = 'Alice'

class DeathmatchClientTest::Audio
  attr_accessor :character_voices
end

def select_voice(h, name, profession, voice)
  program = h.programs.fetch(name)
  program.define_singleton_method(:deathmatch_preferences) { {'character_voices' => {profession => voice}} }
  h.clients.fetch(name).send(:refresh_preferences)
end

def voice_agreement(h, expected = nil)
  values = h.audios.fetch(h.owner).character_voices
  assert(values == expected, "Wrong host voices: #{values.inspect}") if expected
  h.audios.each { |name, audio| assert(audio.character_voices == values, "Voice roster differs for #{name}: #{audio.character_voices.inspect} / #{values.inspect}") }
  values
end

h = DeathmatchLMSTest::Harness.new(users: %w[Alice Bob Carol], bots: 1,
  options: {'deathmatch_professions' => 1, 'mode' => 'deathmatch', 'frag_limit' => 0})
begin
  select_voice(h, 'Alice', 'soldier', 'radio4')
  select_voice(h, 'Bob', 'berserker', 'ai1')
  select_voice(h, 'Carol', 'partisan', 'ai7')
  %w[soldier berserker partisan].each_with_index do |profession, seat|
    h.surfaces.values[seat].on_deathmatch_command.call('profession', profession)
  end
  h.advance(100)
  original = voice_agreement(h)
  assert(original.first(3) == %w[radio4 ai1 ai7] && original[3] != 'radio4', 'Initial choice or bot distinctness failed')
  durable = h.room.events('Alice').map(&:dup)
  select_voice(h, 'Bob', 'berserker', 'ai4')
  h.advance(30)
  assert(voice_agreement(h)[1] == 'ai4', 'Saving preferences did not update other listeners')
  assert(h.room.events('Alice') == durable, 'Cosmetic preference wrote durable gameplay events')
  host, guest = h.clients.values_at('Alice', 'Bob')
  body = {'action' => 'voice', 'g' => guest.instance_variable_get(:@generation),
    'r' => guest.instance_variable_get(:@roster), 'entry' => guest.send(:voice_entry, 1), 'profession' => 'berserker', 'voice' => 'ai1'}
  [body.merge('seat' => 0), body.merge('voice' => 'player'), body.merge('voice' => '../asset'),
    body.merge('voice' => ['ai1']), body.merge('profession' => 'soldier'), body.merge('entry' => 123),
    body.merge('g' => -1), body.merge('g' => body['g'].to_f), body.merge('entry' => body['entry'].to_f), body.merge('r' => 'old')].each do |bad|
    guest.send(:emit_event, bad)
    h.advance(6)
    assert(voice_agreement(h)[1] == 'ai4', 'Malformed or foreign-seat preference was accepted')
  end
  h.native_bus.sessions['Bob'].fail_next = true
  select_voice(h, 'Bob', 'berserker', 'ai1')
  h.advance(180)
  assert(voice_agreement(h)[1] == 'ai1', 'Reliable failure/reconnect lost preferred voice')
  selected = voice_agreement(h)
  h.transfer_to('Carol')
  h.advance(100)
  assert(voice_agreement(h) == selected, 'Owner handover changed stable voices')
  h.leave('Bob')
  h.advance(20)
  h.enter('Bob')
  h.join_game('Bob')
  select_voice(h, 'Bob', 'mercenary', 'ai6')
  assert(h.clients['Bob'].send(:voice_entry, 1).is_a?(String), 'Rejoin did not exercise the native string entry token')
  h.surfaces['Bob'].on_deathmatch_command.call('profession', 'mercenary')
  h.advance(60)
  assert(voice_agreement(h)[1] == 'ai6', 'Rejoined profession inherited the old voice')
  h.enter('Dave')
  h.advance(30)
  assert(h.clients['Dave'].instance_variable_get(:@side).nil?, 'Late observer unexpectedly occupies a seat')
  voice_agreement(h)
  puts 'PASS native voice preference -> authenticated host roster -> all listeners; save, invalid input, reconnect, owner transfer, rejoin and late observer'
ensure
  h.close
end

h = DeathmatchClientTest::Harness.new
begin
  h.advance(12)
  host, guest = h.clients.values_at('Alice', 'Bob')
  expected = voice_agreement(h)
  assert(expected == %w[player player] && h.channels['Bob'].event_sent.empty?, 'Defaults sent unnecessary reliable traffic or old-client fallback changed')
  packet = JSON.parse(h.channels['Alice'].sent.reverse.find { |data| JSON.parse(data).dig('d', 'action') == 'voices' })
  [['Bob', packet], ['Alice', packet.merge('e' => 'old')], ['Alice', packet.merge('m' => 'old')],
    ['Alice', packet.merge('n' => 0)]].each do |sender, bad|
    guest.send(:receive_voice_roster, sender, bad)
    guest.send(:synchronize_character_voices)
    assert(h.audios['Bob'].character_voices == expected, 'Spoofed or stale roster accepted')
  end
  [nil, [], [[0, 'soldier', 'ai7'], [0, 'soldier', 'player']],
    [[10, 'soldier', 'ai2'], [0, 'soldier', 'player']], [[0.0, 'soldier', 'ai2'], [0, 'soldier', 'player']],
    [[0, 'mercenary', 'ai5'], [0, 'soldier', 'player']]].each do |rows|
    assert(!guest.send(:valid_voice_rows?, rows), 'Invalid roster rows accepted')
  end
  host.define_singleton_method(:send_voice_roster) {}
  guest.send(:clear_voice_roster, reset_sequence: true)
  h.advance(10)
  assert(h.audios['Bob'].character_voices.nil? && guest.snapshot, 'Old host without optional voices broke snapshots/default fallback')
  puts 'PASS optional old-host field fallback and strict roster sender/match/epoch/sequence/entry/profession validation'
ensure
  h.close
end

h = DeathmatchSessionTest::Harness.new(users: ['Alice'], bots: 7, options: {'deathmatch_professions' => 1, 'frag_limit' => 0})
begin
  h.surfaces['Alice'].on_deathmatch_command.call('profession', 'soldier')
  h.advance(60)
  values = h.audios['Alice'].character_voices
  assert(values.length == 8 && values.first(4).uniq.length == 4 && values.tally.values == [2, 2, 2, 2], 'Bots repeat before exhaustion')
  packet = h.native_bus.sessions['Alice'].sent.map { |data, _| JSON.parse(data) }.find { |row| row.dig('d', 'action') == 'voices' }
  body = {'action' => 'voices', 'g' => 2_147_483_647, 'r' => 'f' * 12,
    'voices' => Array.new(8) { ['f' * 64, 'soldier', 'radio5'] }}
  wire = h.clients['Alice'].send(:encode_packet, body, kind: 'state', sequence: 2_147_483_647)
  assert(wire.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES, 'Worst-sized eight-seat voice roster exceeded cap')
  puts "PASS eight-seat deterministic balanced exhaustion and bounded roster: #{wire.bytesize} bytes"
ensure
  h.close
end

h = DeathmatchSessionTest::Harness.new(options: {'deathmatch_professions' => 1, 'frag_limit' => 0})
begin
  select_voice(h, 'Alice', 'soldier', 'radio4')
  select_voice(h, 'Bob', 'soldier', 'radio5')
  h.surfaces.each_value { |surface| surface.on_deathmatch_command.call('profession', 'soldier') }
  h.advance(80)
  voice_agreement(h, %w[radio4 radio5])
  programs = h.clients.to_h do |name, client|
    program = RadarProgramProbe.new
    audio = GameRoomDeathmatch::Audio.new(program)
    audio.load
    client.instance_variable_set(:@audio, audio)
    [name, program]
  end
  h.advance(10)
  engine = h.clients['Alice'].engine
  engine.players.each_with_index do |player, seat|
    player.x, player.y, player.angle, player.shield_left = 4.0, 4.0 + seat * 4, seat.zero? ? 0.0 : 180.0, 0.0
  end
  assert(engine.command(0, 'fire'), 'Real host shot was refused')
  hit = engine.snapshot['fx'].find { |row| row[1] == 'hit' && row[2] == 1 }
  assert(hit, 'Real host shot did not hit Bob')
  h.advance(10)
  engine.players[0].health = 7
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(1)
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(10)
  death = engine.snapshot['fx'].find { |row| row[1] == 'death' && row[2] == 0 }
  assert(death, 'Real guest shot did not kill Alice')
  assets = [GameRoomDeathmatch::CharacterVoices.asset('soldier', 'radio5', 'hit', hit.first),
    GameRoomDeathmatch::CharacterVoices.asset('soldier', 'radio4', 'death', death.first)]
  programs.each do |name, program|
    assets.each do |asset|
      assert(program.sounds.any? { |id, _, sound| id == asset && sound.plays > 0 }, "#{name} did not render agreed #{asset}")
    end
  end
  puts 'PASS real Engine host hit and guest EventChannel kill render both selected victim voices through actual Audio on both clients'
ensure
  h.close
end
