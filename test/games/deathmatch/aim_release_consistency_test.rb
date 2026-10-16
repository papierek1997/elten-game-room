if ARGV.first
  ENV['ELTEN_TEST_NATIVE_UI'] = '1'
  require_relative '../../support/binary_rules_load'
end
require_relative 'support/aim_v13'

# Real client/engine/audio and native ELTEN controls; the relay and sound output
# are local probes. No physical keyboard, live account or listening claim.
def aim_release_trial(actor:, bearing:, distance:, reaction:, direction: 1)
  map = DeathmatchAimV13.map
  h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
    engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args.merge(map: map)) })
  h.clients.each_value do |client|
    client.instance_variable_set(:@map, map)
    client.instance_variable_set(:@doors, GameRoomDeathmatch::Doors.new(map))
  end
  h.advance(100)
  driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = driver
  EltenAPI::KeyboardState.reset
  seat = actor == 'Alice' ? 0 : 1
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: seat, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  surface.fields.first.instance_variable_set(:@clock, -> { h.now })
  surface.instance_variable_get(:@mouse).define_singleton_method(:sample) { |**_| {aim: 0.0, fire: false, commands: []} }
  form = GameRoomUI::Form.new(surface.fields, quiet: true)
  form.focus
  client = h.clients.fetch(actor)
  audio = GameRoomDeathmatch::Audio.new(RadarProgramProbe.new, clock: -> { h.now })
  audio.map = map
  audio.load
  client.instance_variable_set(:@audio, audio)
  client.attach_view(form, surface)
  engine = h.clients['Alice'].engine
  player, enemy = engine.players.values_at(seat, 1 - seat)
  player.x, player.y, player.angle = 20.0, 20.0, 0.0
  radians = direction * bearing * Math::PI / 180.0
  enemy.x, enemy.y = 20 + distance * Math.sin(radians), 20 + distance * Math.cos(radians)
  other = h.clients.fetch(actor == 'Alice' ? 'Bob' : 'Alice')
  step = ->(events = [], held = []) do
    driver.frame(form, events, held: held)
    h.native_bus.finish
    other.frame
  end
  10.times { step.call }
  caught_at, released_at, release_heading = nil, nil, nil
  key = direction == 1 ? 0x27 : 0x25
  held_before = false
  300.times do
    released = caught_at && h.now >= caught_at + reaction
    released_at ||= h.now if released
    release_heading ||= player.angle if released && actor == 'Alice'
    held = !released
    events = held == held_before ? [] : held ? [[key, true, driver.state([key])]] : [[key, false]]
    step.call(events, held ? [key] : [])
    held_before = held
    target = audio.instance_variable_get(:@lock_target)
    caught_at ||= h.now if target == 1 - seat
    if caught_at
      assert(target == 1 - seat, "#{actor}/#{bearing}/#{direction}: stationary target lost audio at #{h.now - caught_at}s")
      if actor == 'Alice' || h.now - caught_at >= 0.2
        assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, seat, map: map) == target,
          "#{actor}/#{bearing}/#{direction}: settled lock disagrees with actual shot geometry")
      end
    end
    assert(player.angle == release_heading, 'Host rotated after release') if release_heading
    break if released_at && h.now >= released_at + 1.5
  end
  assert(caught_at && released_at, 'Fixture failed to acquire/release the target')
  assert(h.native_bus.sessions.values.all? { |session| session.sent.all? { |packet, _| packet.bytesize <= 1100 } },
    'Aiming changed the transport packet budget')
ensure
  h&.close
end

fixtures = [[8.0, 10.0], [36.51508070683195, 5.54073898081694],
  [173.4459127533739, 7.637756126336432], [151.20595102555265, 5.151087599260607]]
%w[Alice Bob].product(fixtures, [0.0, 0.15, 0.25], [1, -1]).each do |actor, (bearing, distance), reaction, direction|
  aim_release_trial(actor: actor, bearing: bearing, distance: distance, reaction: reaction, direction: direction)
end
puts 'PASS 48 coupled native-input/client/audio trials: host/guest, initial-step capture, both directions, 0/150/250ms reaction within the brake, lock beyond prediction timeout and unchanged packet budget'

# Confirmed rounded headings may retain sub-centidegree precision, but genuine
# server corrections, new lives and resets must still replace predictions.
input = DeathmatchAimV13::Input.new(target: true)
surface = input.surface
[29.258461538460214, 359.9999].each do |heading|
  row = input.engine.snapshot
  row['p'][0][2] = heading.round(2) % 360
  surface.instance_variable_set(:@heading, heading)
  surface.instance_variable_set(:@heading_at, input.clock.now)
  surface.instance_variable_set(:@heading_life, row['p'][0][9])
  surface.present(row, '')
  input.clock.now += 2
  assert(surface.aim_snapshot['p'][0][2] == heading, 'Confirmed rounded heading expired, including north wrap')
  row = Marshal.load(Marshal.dump(row))
  row['p'][0][2] = 90
  surface.present(row, '')
  assert(surface.aim_snapshot['p'][0][2] == 90, 'A real correction was hidden by prediction')
end
puts 'PASS rounding confirmation and genuine correction after timeout'
