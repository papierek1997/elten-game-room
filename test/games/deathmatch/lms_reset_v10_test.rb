require_relative '../../support/deathmatch_lms'
$game_room_test_user = 'Alice'
map = GameRoomDeathmatch::Maps::Map.new(id: 'lms_world', name: 'LMS world', width: 32, height: 24,
  tile_runs: [['1', 768]], doors: [{x: 16, y: 16, label: '1'}], loot_header: '4', ambient: [], entities: [], warnings: [])
fetch = GameRoomDeathmatch::Maps.method(:fetch)
GameRoomDeathmatch::Maps.define_singleton_method(:fetch) { |id| id == 'arena' ? map : fetch.call(id) }
h = DeathmatchLMSTest::Harness.new
begin
  h.end_round
  host = h.clients['Alice']
  old = host.engine
  old.inventories[0].pickup(2)
  old.command(0, 'weapon_select_2')
  old.players[0].ammo = 2
  old.command(0, 'reload')
  old.players[0].health = 35
  old.doors.enter(16, 16)
  old.presents.drop(4, 4, 1)
  h.advance(3)
  assert(old.doors.open?(0) && old.presents.slots.any?(&:active) && old.players[0].reload_left > 0, 'World fixture was not dirty')
  assert(h.clients['Bob'].snapshot['d'] == old.doors.state, 'Guest did not receive dirty doors')
  h.surfaces.each_value { |surface| surface.controls = {forward: 1, fire: true, commands: ['jump']} }
  h.now = host.instance_variable_get(:@round_restart_at)
  h.advance(5, seconds: 0)
  engine = host.engine
  expected = GameRoomDeathmatch::Engine.new(player_count: 2, scores: h.replay.state[:scores], deaths: h.replay.state[:deaths],
    kill_sequence: h.replay.state[:kill_sequence], map: map, seed: host.instance_variable_get(:@match).to_i(16))
  expected.configure_lives([3, 3], h.replay.state[:deaths])
  expected.configure_professions(h.replay.state[:professions])
  assert(engine.snapshot == expected.snapshot, 'Full world reset differs from fresh match')
  %i[@inventories @presents @reloads @weapon_cooldowns @cooldowns @armed @command_fire @melee_left @queued_shots @needs_release].each do |key|
    assert(Marshal.dump(engine.instance_variable_get(key)) == Marshal.dump(expected.instance_variable_get(key)), "Old world field survived: #{key}")
  end
  assert(h.surfaces.values.all? { |surface| !surface.controls[:fire] && surface.controls[:forward] == 0 && surface.controls[:commands].empty? }, 'Held input survived the round')
  assert(host.instance_variable_get(:@held_attacks).empty? &&
    host.instance_variable_get(:@inputs).values.all? { |_at, input|
      input.values_at(:forward, :strafe, :turn) == [0, 0, 0] && input[:held] == false
    }, 'Queued remote motion or held trigger survived the round')
  assert(h.clients['Bob'].snapshot['l'] == expected.snapshot['l'] && h.clients['Bob'].snapshot['d'] == expected.snapshot['d'], 'Guest retained old loot/doors')
  assert(h.audios.values.all? { |audio| audio.resets > 0 }, 'Round did not reset audio effects')
  h.assert_agreement
  puts 'PASS accepted reset clears winner health/inventory/reloads, presents/drops, doors, cooldowns, attacks, held input and audio; fresh MK-14/spawns on both clients'
ensure
  h.close
end
