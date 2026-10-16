require_relative '../../support/deathmatch_lms'
require_relative '../../support/deathmatch_levelled_sessions'
$game_room_test_user = 'Alice'

def choose(h, name, id)
  assert(h.surfaces[name].on_deathmatch_command.call('profession', id), 'Choice refused')
  h.advance(25)
end

def synchronize_snapshot(h)
  h.clients.fetch(h.owner).instance_variable_set(:@next_send, 0.0)
  h.advance(4, seconds: 0)
  expected = h.clients.fetch(h.owner).snapshot
  players = expected['p'].map { |row| row.map { |value| value.is_a?(Float) ? value.round(2) : value } }
  h.clients.each do |name, client|
    assert(client.snapshot['c'] == expected['c'], "Combat snapshot disagrees for #{name}")
    actual = client.snapshot['p'].map { |row| row.map { |value| value.is_a?(Float) ? value.round(2) : value } }
    assert(actual == players, "Player snapshot disagrees for #{name}")
  end
end

h = DeathmatchLMSTest::Harness.new(users: %w[Alice Bob Carol], options: {'deathmatch_professions' => 1, 'mode' => 'deathmatch', 'frag_limit' => 0})
begin
  choose(h, 'Alice', 'berserker')
  choose(h, 'Bob', 'partisan')
  choose(h, 'Carol', 'mercenary')
  h.advance(60)
  e = h.clients['Alice'].engine
  e.players.each_with_index { |p, i| p.x, p.y, p.angle, p.shield_left = 4 + 10 * i, 4, 0, 0 }
  h.surfaces['Bob'].controls[:commands] = ['ability_left']
  h.advance(2)
  h.surfaces['Bob'].controls[:commands] = []
  h.advance(6)
  assert(e.snapshot['fx'].any? { |fx| fx[1] == 'dodge' }, 'Remote dodge did not reach owner')
  assert((e.players[1].x - 9).abs < 0.001, 'Remote dodge did not move five fields')
  synchronize_snapshot(h)
  h.surfaces['Alice'].controls[:commands] = ['weapon_select_4', 'ability_left']
  h.advance(1)
  h.surfaces['Alice'].controls[:commands] = []
  h.advance(6)
  assert(e.snapshot['fx'].any? { |fx| fx[1] == 'charge' }, 'Host charge missing')
  synchronize_snapshot(h)
  h.advance(150)
  shooter, victim = e.players.values_at(1, 0)
  shooter.x, shooter.y, shooter.angle = 4, 4, 0
  victim.x, victim.y, victim.health, victim.shield_left = 4, 7, 50, 0
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(3)
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(6)
  assert(victim.health == 20, 'Network bow impact')
  assert(GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 3)[0][5] == 2, 'Network poison source')
  synchronize_snapshot(h)
  h.advance(60)
  assert(victim.health == 17, 'One 3-HP poison tick should round up after 20% Berserker resistance')
  e.send(:clear_poison, 0, 'poison_cure')
  synchronize_snapshot(h)
  h.advance(300)
  assert(h.replay.state[:professions] == %w[berserker partisan mercenary], 'Combat changed chosen professions')
  e.players[0].x, e.players[0].y, e.players[0].angle = 4, 4, 0
  e.players[1].x, e.players[1].y = 24, 4
  e.players[2].x, e.players[2].y, e.players[2].health, e.players[2].shield_left = 4, 7, 35, 0
  prior = h.replay.state[:kill_sequence]
  h.surfaces['Alice'].controls[:fire] = true
  h.until_state('Berserker real kill not accepted') { h.replay.state[:kill_sequence] > prior }
  h.surfaces['Alice'].controls[:fire] = false
  h.advance(4)
  assert(GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 3)[0][3] > 0, 'Accepted Berserker kill did not grant rage')
  synchronize_snapshot(h)
  h.transfer_to('Carol')
  assert(h.replay.state[:professions] == %w[berserker partisan mercenary], 'Owner handover lost choices')
  h.assert_agreement
  h.leave('Bob')
  h.advance(20)
  h.enter('Bob')
  h.join_game('Bob')
  assert(h.replay.state[:professions][1].nil?, 'Rejoining seat kept its old profession')
  assert(h.clients['Carol'].engine.players[1].health.zero?, 'Rejoined human spawned before choosing')
  choose(h, 'Bob', 'soldier')
  assert(h.replay.state[:professions][1] == 'soldier', 'Rejoining choice was not committed')
  h.enter('Dave')
  h.join_game('Dave')
  assert(h.replay.state[:professions][3].nil? && h.clients['Carol'].engine.players[3].health.zero?, 'Late human spawned before choosing')
  choose(h, 'Dave', 'mercenary')
  assert(h.clients['Carol'].engine.players[3].health == 125, 'Late entrant loadout')
  h.assert_agreement
  puts 'PASS native EventChannel charge/dodge/poison/entrench snapshots, owner handover, leave/rejoin and late choice'
ensure
  h.close
end

h = DeathmatchLMSTest::Harness.new(options: {'deathmatch_professions' => 1})
begin
  choose(h, 'Alice', 'partisan')
  choose(h, 'Bob', 'soldier')
  h.advance(60)
  e = h.clients['Alice'].engine
  source, target = e.players
  source.x, source.y, source.angle = 4, 4, 0
  target.x, target.y, target.health, target.shield_left = 4, 7, 20, 0
  h.surfaces['Alice'].controls[:fire] = true
  h.advance(2)
  h.surfaces['Alice'].controls[:fire] = false
  h.until_state('Poison kill was not committed through SessionRunner', count: 180) { h.replay.state[:kill_sequence] == 1 }
  assert(h.replay.state[:lives] == [3, 2] && h.replay.state[:scores] == [1, 0], 'Poison kill lost credit/life')
  h.assert_agreement
  h.respawn(1)
  2.times do |i|
    h.hit(0, 1)
    h.advance(130)
    h.respawn(1) if i.zero?
  end
  h.until_state('LMS round not sealed') { h.replay.state[:round_phase] == :intermission }
  h.now = h.clients['Alice'].instance_variable_get(:@round_restart_at)
  h.advance(6, seconds: 0)
  assert(h.replay.state[:round] == 2 && h.replay.state[:professions] == %w[partisan soldier], 'Round reset asked for another choice')
  assert(h.clients['Alice'].engine.weapon(0).id == 13, 'New round lost the chosen start weapon')
  h.assert_agreement
  puts 'PASS poison kill -> EventChannel snapshot -> SessionRunner accepted frag/LMS life; profession survives respawn and next round'
ensure
  h.close
end

h = DeathmatchSessionTest::Harness.new(users: ['Alice'], bots: 1, options: {'deathmatch_professions' => 1})
begin
  h.advance(30)
  assert(h.replay.state[:professions] == [nil, 'soldier'], 'Bot is not an immediate Soldier')
  assert(h.clients['Alice'].engine.players[0].health.zero? && h.clients['Alice'].engine.players[1].health == 100, 'Bot waits for human choice')
  puts 'PASS bots use Soldier while human is pending'
ensure
  h.close
end

h = DeathmatchLMSTest::Harness.new(options: {'deathmatch_professions' => 1, 'mode' => 'deathmatch', 'frag_limit' => 0, 'map' => 'rtr_arena'})
begin
  choose(h, 'Alice', 'partisan')
  choose(h, 'Bob', 'partisan')
  h.advance(60)
  e = h.clients['Alice'].engine
  source, victim = e.players
  source.x, source.y, source.angle = 4, 4, 0
  victim.x, victim.y, victim.health, victim.shield_left = 4, 7, 200, 0
  h.surfaces['Alice'].controls[:fire] = true
  h.advance(3)
  h.surfaces['Alice'].controls[:fire] = false
  h.advance(150)
  before = GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[1][6]
  h.surfaces['Alice'].controls[:fire] = true
  h.advance(3)
  h.surfaces['Alice'].controls[:fire] = false
  after = GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[1][6]
  assert(after > before, 'Second network arrow did not reset poison duration')
  synchronize_snapshot(h)
  item = e.presents.slots.first
  item.x, item.y, item.kind, item.active = victim.x.round, victim.y.round, 1, true
  h.advance(3)
  assert(GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[1][5].zero?, 'Network medkit did not cure Partisan')
  synchronize_snapshot(h)
  e.presents.slots.each { |slot| slot.active = false; slot.ready_at = 1000 }
  h.advance(150)
  h.surfaces['Alice'].controls[:fire] = true
  h.advance(3)
  h.surfaces['Alice'].controls[:fire] = false
  assert(GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[1][5] == 1, 'Final network arrow missed')
  h.advance(1505)
  assert(victim.health > 0 && GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[1][5].zero?, 'Network poison did not expire')
  synchronize_snapshot(h)
  puts 'PASS network poison refresh, medkit cure and natural expiry agree on both clients'
ensure
  h.close
end
