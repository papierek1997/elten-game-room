require_relative '../../support/deathmatch_world'

failures = []
checks = 0
run = ->(name, &block) do
  begin
    block.call
    checks += 1
    puts "PASS #{name}"
  rescue StandardError => error
    failures << {name: name, error: "#{error.class}: #{error.message}", location: error.backtrace.first(4)}
    warn "FAIL #{name}: #{error.message}\n#{error.backtrace.first(4).join("\n")}"
  end
end

run.call('eight real seats, all 128 loot slots, one claimant, uncapped HP, found weapon, actual Audio and packet bounds') do
  h = DeathmatchWorldTest::Harness.new(map: 'rtr_squaremap', players: %w[Alice Bob Carol Dave Eve Frank Grace Heidi]).connect
  begin
    engine = h.engine
    assert(engine.presents.slots.length == 128 && engine.presents.slots.none?(&:active), 'Maximum-loot map did not start empty')
    engine.players.each { |p| p.x, p.y = 1.0, 1.0 }
    engine.presents.slots.each_with_index do |item, i|
      item.x, item.y, item.kind, item.weapon_id, item.active = 4, 4, i.even? ? 1 : 2, i % 13, true
    end
    h.advance(12)
    decoded = GameRoomDeathmatch::Presents.decode(h.guest.snapshot.fetch('l'), engine.map)
    assert(decoded.length == 128 && decoded.none?(&:nil?), 'Native transport lost active loot among the 128 slots')
    assert(h.guest.snapshot['l'] == engine.presents.state, 'Native transport changed a coordinate, kind or weapon in the 128 loot slots')
    assert(h.guest.snapshot['p'].all? { |p| p.length == 15 }, 'Native transport dropped the inventory extension')
    voices = h.audios['Bob'].instance_variable_get(:@present_sounds).values.map(&:dup)
    assert(voices.length == 8 && voices.all? { |s, _f, _e, _d| s.plays > 0 }, 'Actual Audio did not bound and play eight nearby loot voices')
    engine.presents.slots.each { |item| item.active = false }
    engine.players[0].x, engine.players[0].y = 4.0, 4.0
    engine.players[1].x, engine.players[1].y = 4.0, 4.0
    engine.players.drop(2).each { |p| p.x, p.y = 1.0, 1.0 }
    item = engine.presents.slots.first
    item.x, item.y, item.kind, item.active = 4, 4, 1, true
    h.advance(4)
    assert(engine.players[0].health == 125 && engine.players[1].health == 100, 'Simultaneous players both claimed one health item')
    item.active = true
    h.advance(4)
    assert(h.guest.snapshot['p'][0][3] == 150, 'Health above 125 did not survive the production transport')
    assert(h.plays('rtr_present_health_take') == 2, 'Actual Audio missed or duplicated the two health pickups')
    item.kind, item.weapon_id, item.active = 2, 1, true
    h.advance(4)
    assert(h.guest.snapshot['p'][0][14][1] == 1 && h.guest.snapshot['p'][1][14][1] == 0, 'Found-weapon mask was lost or granted to both claimants')
    assert(h.plays('rtr_present_weapon_take') == 1, 'Actual Audio missed the acquired weapon')
    item.active = true
    h.advance(4)
    h.command('weapon_next', 'Alice')
    assert(h.guest.snapshot['p'][0][12, 3] == [1, 3, engine.inventories[0].owned_mask], 'Duplicate present did not add exactly one M-60 clip')
    assert(h.audios['Bob'].instance_variable_get(:@present_sounds).empty?, 'Collected beacons kept playing')
    assert(voices.all? { |s, _f, _e, _d| s.closed }, 'Removed loot voices leaked sound handles')
    puts "  max_packet_bytes=#{h.assert_packet_bound}; loot_slots=#{decoded.length}; guest_HP=#{h.guest.snapshot['p'][0][3]}"
    h.close
    assert(h.programs.values.all? { |p| p.probe.sounds.all? { |_a, _l, s| s.closed } }, 'Closing the client leaked real Audio handles')
  ensure
    h.close
  end
end

run.call('original rectangular-map door opens by guest movement, closes by time, and reaches real Audio') do
  h = DeathmatchWorldTest::Harness.new(map: 'rtr_something').connect
  begin
    engine = h.engine
    choices = engine.doors.definitions.each_with_index.flat_map do |door, index|
      [[0, 1, 0], [1, 0, 90]].filter_map do |dx, dy, angle|
        x, y = door.values_at(:x, :y)
        [index, x, y, dx, dy, angle] if [-1, 0, 1].all? { |n| engine.map.walkable?(x + n * dx, y + n * dy, 0.35) }
      end
    end
    assert(!choices.empty?, 'Door map fixture has no walkable entry corridor')
    index, x, y, dx, dy, angle = choices.first
    alice, bob = engine.players
    alice.x, alice.y, bob.x, bob.y, bob.angle = x + dx, y + dy, x - dx, y - dy, angle
    alice.health, alice.shield_left, bob.shield_left = 5000, 0, 0
    h.advance(4)
    assert(!engine.doors.open?(index), 'Original map door started open')
    assert(h.sounds(asset: 'deathmatch_radar').none? { |_, _, sound| sound.playing? }, 'Real guest radar sounded through a closed original door')
    h.input(forward: 1)
    20.times do
      h.advance(1, seconds: 0.02)
      break if engine.doors.open?(index)
    end
    assert(engine.doors.open?(index), 'Movement input never opened the original door')
    assert(Math.hypot(bob.x - (x - dx), bob.y - (y - dy)) >= 0.5, 'Door opened without entering its rounded cell')
    h.input(forward: 0)
    h.advance(5, seconds: 0.02)
    label = engine.doors.definitions[index][:label]
    label = 'default' unless GameRoomDeathmatch::WorldAudio::DOOR_LABELS.include?(label)
    assert(h.guest.snapshot['d'].to_i(16)[index] == 1, 'Door entry did not reach the guest')
    assert(h.plays("rtr_door_#{label}_open") >= 1, 'Actual Audio missed the positioned door-open event')
    bob.x, bob.y = x - dx, y - dy
    h.advance(4)
    radar = h.sounds(asset: 'deathmatch_radar').last.last
    assert(radar.playing?, 'Guest radar did not acquire through the open door')
    h.input(fire: true)
    h.advance(2)
    h.input(fire: false)
    h.advance(3)
    assert(alice.health == 5000, 'Basic gunfire ignored the original open-door blocking quirk')
    h.advance(50)
    assert(!engine.doors.open?(index) && h.guest.snapshot['d'].to_i(16)[index].zero?, 'Door failed to auto-close on the authoritative clock')
    assert(h.plays("rtr_door_#{label}_close") >= 1 && !radar.playing?, 'Close event or closed-door radar state was lost')
    assert(h.audios['Bob'].instance_variable_get(:@door_sounds).length <= 12, 'Door-loop budget exceeded twelve voices')
    h.assert_packet_bound
  ensure
    h.close
  end
end

run.call('all thirteen legacy weapon attacks reach real Engine and guest Audio; automatic, semi and melee modes') do
  GameRoomDeathmatch::Weapons::DATA.first(13).each do |weapon|
    h = DeathmatchWorldTest::Harness.new.connect
    begin
      h.setup_combat
      h.prize(2, weapon.id) unless [0, 4, 9].include?(weapon.id)
      h.select(weapon.id)
      before = h.engine.players[1].ammo
      h.input(fire: true)
      h.advance(60, seconds: 0.02)
      h.input(fire: false)
      h.advance(6, seconds: 0.02)
      attacker, victim = h.engine.players.values_at(1, 0)
      hits = (5000 - victim.health) / weapon.damage
      assert(hits == (weapon.fire_mode == :auto ? before - attacker.ammo : 1), "Wrong native hit/ammo count for #{weapon.name}: #{hits}")
      assert(hits >= 2, "Automatic weapon #{weapon.name} did not repeat") if weapon.fire_mode == :auto
      assert(attacker.ammo == -1, "Melee #{weapon.name} consumed sentinel ammo") if weapon.fire_mode == :melee
      asset = weapon.id.zero? ? 'deathmatch_shot' : "rtr_weapon_#{weapon.id}_fire"
      plays = h.sounds.select { |a, _l, _s| a == asset || weapon.fire_mode == :melee && a.start_with?(asset) }.sum { |_a, _l, s| s.plays }
      assert(plays >= 1, "Real Audio did not play #{weapon.name}")
      assert(h.guest.snapshot['p'][1][12] == weapon.id, "Guest inventory changed weapon #{weapon.id}")
      h.assert_packet_bound
    ensure
      h.close
    end
  end
end

run.call('per-weapon background reloads and finite clips over native commands') do
  h = DeathmatchWorldTest::Harness.new.connect
  begin
    h.setup_combat
    h.prize(2, 1)
    h.input(fire: true)
    h.advance(2)
    h.input(fire: false)
    h.advance(3)
    h.command('reload')
    h.select(1)
    assert(h.engine.players[1].reload_left.zero?, 'Inactive MK-14 reload blocked M-60')
    h.input(fire: true)
    h.advance(2)
    h.input(fire: false)
    h.advance(3)
    h.command('reload')
    h.advance(78)
    h.select(0)
    assert(h.guest.snapshot['p'][1][4] == 50 && h.guest.snapshot['p'][1][5].zero? && h.guest.snapshot['p'][1][13] == 3,
      'Inactive MK-14 did not finish with one reserve clip consumed')
    h.select(1)
    h.advance(25)
    assert(h.guest.snapshot['p'][1][4] == 70 && h.guest.snapshot['p'][1][5].zero? && h.guest.snapshot['p'][1][13] == 1,
      'M-60 background reload did not finish independently')
    h.input(fire: true)
    h.advance(2)
    h.input(fire: false)
    h.advance(3)
    ammo = h.engine.players[1].ammo
    h.command('reload')
    h.advance(110)
    assert(h.engine.players[1].ammo == ammo && h.engine.players[1].reload_left.zero?, 'Last finite clip incorrectly enabled another reload')
    assert(h.plays('deathmatch_reload') == 1 && h.plays('rtr_weapon_1_reload') == 1, 'Reload Audio did not identify the actual weapons')
  ensure
    h.close
  end
end

run.call('native keyboard bracket selection and semi-automatic release/repress during cooldown') do
  h = DeathmatchWorldTest::Harness.new.connect
  begin
    h.setup_combat
    h.prize(2, 2)
    keys = h.native_guest
    keys.wait(6)
    keys.tap(0xDD)
    keys.wait(8)
    assert(h.engine.weapon(1).id == 2 && h.guest.snapshot['p'][1][12] == 2, 'Native bracket never selected the acquired semi-automatic')
    keys.press(0x4B)
    keys.wait(4, held: [0x4B])
    assert(h.engine.players[1].ammo == 4, 'Native first semi-automatic press did not fire exactly once')
    keys.release(0x4B)
    keys.wait(2)
    keys.press(0x4B)
    keys.wait(35, held: [0x4B])
    commands = h.packets('Bob', reliable: true).map { |p| p.dig('d', 'command') }
    assert(h.engine.players[1].ammo == 3,
      "Semi-automatic re-press held beyond cooldown was lost: ammo=#{h.engine.players[1].ammo}, commands=#{commands.inspect}")
    keys.wait(35, held: [0x4B])
    assert(h.engine.players[1].ammo == 3, 'Held semi-automatic repeated after cooldown')
    keys.release(0x4B)
    keys.wait(4)
    keys.press(0x4B)
    keys.wait(5, held: [0x4B])
    assert(h.engine.players[1].ammo == 2 && h.plays('rtr_weapon_2_fire') == 3, 'New native press did not rearm or sounded twice')
  ensure
    h.close
  end
end

run.call('stale automatic snapshot cannot suppress release after native selection to melee') do
  h = DeathmatchWorldTest::Harness.new.connect
  begin
    h.setup_combat
    keys = h.native_guest
    keys.wait(6)
    assert(h.guest.snapshot['p'][1][12] == 0, 'Stale-weapon fixture did not start on MK-14')
    h.native_bus.sessions['Alice'].drop = true
    keys.tap(0xDD)
    keys.tap(0x4B)
    keys.wait(15)
    commands = h.packets('Bob', reliable: true).map { |p| p.dig('d', 'command') }
    assert(h.engine.weapon(1).id == 4 && h.guest.snapshot['p'][1][12] == 0, 'Fixture failed to separate authoritative fists from stale MK-14 snapshot')
    assert(h.engine.players[0].health == 5000,
      "Native released quick tap hit with stale weapon snapshot: HP=#{h.engine.players[0].health}, commands=#{commands.inspect}")
  ensure
    h.close
  end
end

run.call('queued melee cancels on focus loss, guest network wait, and host control pause') do
  [:focus, :network_wait, :host_pause].each do |mode|
    h = DeathmatchWorldTest::Harness.new.connect
    begin
      h.setup_combat
      h.select(4)
      h.input(fire: true)
      h.advance(2, seconds: 0.02)
      assert(h.engine.instance_variable_get(:@melee_left)[1], "#{mode}: fixture did not arm real melee")
      case mode
      when :focus then h.surfaces['Bob'].active = false
      when :network_wait then h.guest.instance_variable_set(:@network_wait, true)
      when :host_pause then h.clients['Alice'].instance_variable_set(:@control_ready, false)
      end
      h.advance(12, seconds: 0.02)
      assert(h.engine.players[0].health == 5000 && h.engine.instance_variable_get(:@melee_left)[1].nil?, "#{mode}: canceled melee dealt damage or retained windup")
      h.surfaces['Bob'].active = true
      h.guest.instance_variable_set(:@network_wait, false)
      h.clients['Alice'].instance_variable_set(:@control_ready, true)
      h.advance(15, seconds: 0.02)
      assert(h.engine.players[0].health == 5000, "#{mode}: recovery replayed canceled melee")
      h.input(fire: true)
      h.advance(15, seconds: 0.02)
      assert(h.engine.players[0].health == 4960, "#{mode}: fresh post-recovery melee never rearmed")
    ensure
      h.close
    end
  end
end

run.call('actual death/respawn rejects delayed old-life weapon, fire and release; fresh-life melee survives') do
  h = DeathmatchWorldTest::Harness.new.connect
  begin
    h.setup_combat
    h.select(4)
    template = h.packets('Bob', reliable: true).last['d']
    h.engine.players[1].health = 7
    h.engine.players[0].angle = 180.0
    h.input('Alice', fire: true)
    h.advance(1)
    h.input('Alice', fire: false)
    assert(h.engine.players[1].health.zero? && h.engine.players[1].deaths == 1, 'Fixture did not cause an authoritative death')
    h.commit_kill
    h.advance(230)
    assert(h.engine.players[1].health == 100 && h.engine.weapon(1).id == 4, 'Actual respawn did not select fists')
    h.setup_combat
    h.input(fire: true)
    h.advance(2, seconds: 0.02)
    assert(h.engine.instance_variable_get(:@melee_left)[1], 'Fresh-life melee did not arm')
    %w[fire weapon_next weapon_previous fire_release].each do |command|
      h.guest.send(:emit_event, template.merge('command' => command, 'life' => 0))
    end
    h.advance(10, seconds: 0.02)
    assert(h.engine.weapon(1).id == 4 && h.engine.players[0].health == 4960, 'Old-life command selected a weapon or canceled fresh melee')
    h.input(fire: false)
    h.advance(5)
    h.input(fire: true)
    h.advance(15, seconds: 0.02)
    assert(h.engine.players[0].health == 4920, 'Rejected old-life high sequence poisoned subsequent legitimate commands')
  ensure
    h.close
  end
end

run.call('native stale loot expiry/replay, snapshot authentication, legacy 10/12 columns and recovery Audio baseline') do
  h = DeathmatchWorldTest::Harness.new.connect
  begin
    h.setup_combat
    item = h.engine.presents.slots.first
    item.x, item.y, item.kind, item.active = 7, 4, 1, true
    h.advance(12)
    state = h.packets.reverse.find { |p| p.dig('d', 'action') == 'snapshot' }['d']
    loot = h.packets.reverse.find { |p| p.dig('d', 'action') == 'loot' }
    assert(h.audios['Bob'].instance_variable_get(:@present_sounds).length == 1, 'Stale fixture never created a live beacon')
    h.native_bus.sessions['Alice'].drop = true
    base = 20_000
    55.times do |i|
      h.deliver(state, sequence: base + i)
      h.advance(1, names: ['Bob'])
    end
    assert(!h.guest.paused && !h.guest.snapshot.key?('l'), 'Independent stale loot froze fresh players or retained beacons')
    assert(h.audios['Bob'].instance_variable_get(:@present_sounds).empty?, 'Expired loot kept sounding')
    h.native_bus.sessions['Bob'].deliver('Alice', JSON.generate(loot))
    h.advance(1, names: ['Bob'])
    assert(!h.guest.snapshot.key?('l'), 'Old loot packet revived an expired beacon')
    accepted = h.guest.snapshot
    [['Mallory', nil, nil], ['Bob', nil, nil], ['Alice', 'wrong-epoch', nil], ['Alice', nil, 'wrong-match']].each do |sender, epoch, match|
      h.deliver(state, sequence: 90_000, sender: sender, epoch: epoch, match: match)
      h.advance(1, names: ['Bob'])
      assert(h.guest.snapshot.equal?(accepted), 'Unauthenticated native snapshot replaced accepted state')
    end
    [10, 12].each_with_index do |columns, i|
      legacy = Marshal.load(Marshal.dump(state))
      legacy['state']['p'].map! { |row| row.first(columns).tap { |p| p[3], p[4] = 100, 50 } }
      legacy['state'].delete('d')
      legacy['state']['fx'] = []
      h.deliver(legacy, sequence: base + 100 + i)
      h.advance(1, names: ['Bob'])
      assert(h.guest.snapshot['p'].all? { |row| row.length == columns } && !h.guest.paused, "Legacy #{columns}-column native snapshot rejected")
    end
    h.guest.send(:invalidate_input)
    baseline = Marshal.load(Marshal.dump(state))
    baseline['state']['fx'] = [[90_000, 'health_take', 1, 4, 4, nil]]
    before = h.plays('rtr_present_health_take')
    h.deliver(baseline, sequence: base + 200)
    h.advance(1, names: ['Bob'])
    assert(h.plays('rtr_present_health_take') == before, 'Recovery played historical health pickup as fresh Audio')
    baseline['state']['fx'][0][0] += 1
    h.deliver(baseline, sequence: base + 201)
    h.advance(1, names: ['Bob'])
    assert(h.plays('rtr_present_health_take') == before + 1, 'New effect after baseline remained suppressed')
  ensure
    h.close
  end
end

puts JSON.generate(passed: failures.empty?, passed_scenarios: checks, failed_scenarios: failures.length, failures: failures)
exit(failures.empty? ? 0 : 1)
