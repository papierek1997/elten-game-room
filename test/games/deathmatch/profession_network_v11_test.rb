require_relative '../../support/deathmatch_session'
require_relative '../../support/deathmatch_levelled_sessions'
$game_room_test_user = 'Alice'
h = DeathmatchSessionTest::Harness.new(options: {'deathmatch_professions' => 1, 'frag_limit' => 0})
begin
  h.advance(60)
  assert(h.clients['Alice'].engine.players.all? { |p| p.health == 0 }, 'Unconfirmed humans spawned before choosing')
  assert(h.surfaces['Bob'].on_deathmatch_command.call('profession', 'partisan'), 'Guest could not choose Partisan')
  h.advance(20)
  assert(h.replay.state[:professions] == [nil, 'partisan'], 'EventChannel choice was not accepted by SessionRunner')
  assert(h.room.replay('Alice').to_h == h.room.replay('Bob').to_h, 'Two clients disagree on profession replay')
  assert(h.clients['Alice'].engine.players[1].health == 100 && h.clients['Alice'].engine.weapon(1).id == 13, 'Accepted Partisan did not spawn with Bow')
  assert(h.clients['Alice'].engine.players[0].health == 0, 'Another seat was spawned by the guest choice')
  assert(h.surfaces['Alice'].on_deathmatch_command.call('profession', 'mercenary'), 'Host choice was refused')
  h.advance(20)
  assert(h.replay.state[:professions] == %w[mercenary partisan], 'Host choice was not persisted')
  assert(h.clients['Alice'].engine.players[0].health == 125, 'Mercenary maximum health is wrong')
  h.advance(20)
  assert(h.clients['Bob'].snapshot['c'] == h.clients['Alice'].snapshot['c'], 'Authoritative combat state differs between clients')
  assert(!h.surfaces['Bob'].on_deathmatch_command.call('profession', 'soldier'), 'Choice was mutable after acceptance')
  assert(h.room.events('Alice').count { |e| e['action'] == 'dm_profession' } == 2, 'Choice retry duplicated durable events')
  puts 'PASS native EventChannel -> owner -> SessionRunner -> profession replay, pending targets, loadout and snapshot agreement'
ensure
  h.close
end
