require_relative '../support/background_help_game_screen'

[PongHarness, AudioBallHarness].each do |type|
  harness = type.new(viewers: %w[Alice Bob])
  client = harness.clients.fetch('Alice')
  form = client.instance_variable_get(:@form)
  timer = client.instance_variable_get(:@progress).timer
  screen = GameScreen.allocate
  screen.instance_variable_set(:@game_client, client)
  ticks = 0
  active_tick = client.method(:tick)
  client.define_singleton_method(:tick) { ticks += 1; active_tick.call }

  10.times do
    before = ticks
    harness.now += 0.05
    timer.update
    screen.send(:tick_wait_client, form)
    assert_equal(before + 1, ticks, "#{type}: audio/relay ticked twice on the active native form")
  end

  client.update_table_control('__control_ready' => false)
  before = ticks
  harness.now += 0.05
  timer.update
  screen.send(:tick_wait_client, form)
  assert_equal(before + 1, ticks, "#{type}: transition to new control lost the fallback tick")

  client.detach_view
  before = ticks
  screen.send(:tick_wait_client, form)
  assert_equal(before + 1, ticks, "#{type}: detached view lost work on the general timer")
ensure
  harness&.close
end

puts 'PASS native realtime form: one Pong/Audio Ball maintenance tick, including control-change and detach fallback'
