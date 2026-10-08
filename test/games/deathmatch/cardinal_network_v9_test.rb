require_relative '../../support/deathmatch_keyboard'
GameRoomTestLocalization.use_language('en') if defined?(BinaryRulesLoad)

h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = driver
  EltenAPI::KeyboardState.reset
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 1, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  surface.fields.first.instance_variable_set(:@clock, -> { h.now })
  form = GameRoomUI::Form.new(surface.fields, quiet: true)
  form.focus
  guest = h.clients.fetch('Bob')
  guest.attach_view(form, surface)
  step = ->(events = [], deliver: true) do
    driver.frame(form, events)
    if deliver
      h.native_bus.finish
      h.clients.fetch('Alice').frame
    end
  end
  tap = ->(key) { [[key, true, driver.state([key])], [key, false]] }
  12.times { step.call }
  engine = h.clients.fetch('Alice').engine
  [[0, 270, 90], [45, 0, 90], [90, 0, 180], [359.8, 270, 90]].each do |heading, left, right|
    [[0x51, left, (left - 90) % 360], [0x45, right, (right + 90) % 360]].each do |key, first, second|
      engine.players[1].angle = heading
      65.times { step.call }
      assert(surface.snapshot['p'][1][2] == heading, 'Native guest did not receive the initial host heading')
      SpeechOutput.reset
      step.call(tap.call(key), deliver: false)
      step.call([], deliver: false)
      step.call(tap.call(key), deliver: false)
      assert(surface.snapshot['p'][1][2] == heading, 'Guest prediction test accidentally received a fresh host snapshot')
      labels = {0 => 'North.', 90 => 'East.', 180 => 'South.', 270 => 'West.'}
      assert(SpeechOutput.calls.map(&:first) == [labels.fetch(first), labels.fetch(second)],
        "Guest fast key=#{key} from #{heading} failed cardinal prediction: #{SpeechOutput.calls.inspect}")
      12.times { step.call }
      actual = engine.players[1].angle
      assert(((actual - second + 180) % 360 - 180).abs < 0.000001,
        "Guest relative cardinal deltas reached host as #{actual}, expected #{second}")
    end
  end
  assert(guest.instance_variable_get(:@event_sequence) == 0, 'Cardinals created a reliable command backlog instead of relative aim')
  puts 'PASS native guest Form/KeyboardState -> actual EventChannel -> real host Engine: fast Q,Q and E,E from 0/45/90/359.8, stale snapshots and compass'
ensure
  h.close
end
