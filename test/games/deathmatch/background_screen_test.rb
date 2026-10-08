require_relative '../../support/background_help_game_screen'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/bot'

module EltenAPI::UI
  def loop_update; :host; end
end
class DeathmatchCoveredScene
  include EltenAPI::UI
end

$mainthread = $currentthread = Thread.current
scene = DeathmatchCoveredScene.new
game = GameRoomGames::Deathmatch.new
clients, audios, network = [], [], {}
game.define_singleton_method(:default_options) { super().merge('map' => 'arena') }
game.define_singleton_method(:build_client) do |program, **services|
  audio = DeathmatchClientTest::Audio.new
  client = GameRoomDeathmatch::Client.new(program, self, clock: -> { $help_clock }, audio: audio,
    transport: services[:transport],
    channel_factory: ->(**args) { DeathmatchClientTest::Channel.new(network, **args) })
  clients << client
  audios << audio
  client
end
h, screen = screen_fixture(game, bots: 1)
$lastactivecontrols = [Object.new]
h.as('Alice') { screen.start_covered_session(covered: -> { true }, activity_cursor: 0) }
runner = screen.instance_variable_get(:@session_runner)

def await_deathmatch(scene, runner)
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 8
  until yield
    raise 'Covered Deathmatch did not progress' if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
    $help_clock += 0.016
    scene.send(:loop_update)
    error = runner.take_error
    raise error if error
    sleep 0.001
  end
end

def prepare_deathmatch_kill(engine)
  victim, bot = engine.players
  victim.x, victim.y, victim.health, victim.shield_left = 4, 5, 7, 0
  bot.x, bot.y, bot.angle, bot.shield_left = 4, 2, 0, 0
end

begin
  await_deathmatch(scene, runner) { clients.first.engine }
  prepare_deathmatch_kill(clients.first.engine)
  await_deathmatch(scene, runner) { h.replay('Alice').state[:kill_sequence] == 1 }
  await_deathmatch(scene, runner) { clients.first.context_data['deathmatch_kill'].nil? }
  assert(h.events('Alice').count { |event| event['action'] == 'dm_kill' } == 1, 'Covered kill was not saved exactly once')
  assert(h.replay('Alice').state[:scores] == [0, 1], 'Covered bot kill was credited to the wrong seat')
  assert(audios.first.updates.any? { |snapshot, _, _| snapshot['k'] == 1 }, 'Covered kill never reached audio presentation')
  assert(screen.instance_variable_get(:@layout).nil?, 'Covered Deathmatch created a game form')
  first = clients.first
  h.start
  await_deathmatch(scene, runner) { clients.length == 2 && clients.last.engine }
  assert(first.instance_variable_get(:@closed), 'Rematch retained the old Deathmatch client')
  assert(first.instance_variable_get(:@progress).closed?, 'Rematch retained the old Deathmatch timer')
  prepare_deathmatch_kill(clients.last.engine)
  await_deathmatch(scene, runner) { h.replay('Alice').state[:kill_sequence] == 1 }
  assert(h.events('Alice').count { |event| event['action'] == 'dm_kill' } == 1, 'Rematch carried or duplicated a prior kill')
  runner.close
  scene.send(:loop_update)
  assert(clients.last.instance_variable_get(:@closed), 'Closed table retained its Deathmatch client')
  assert(clients.last.instance_variable_get(:@progress).closed?, 'Closed table retained realtime progress')
  puts 'PASS covered Deathmatch GameScreen/SessionRunner: actual bot combat, durable kill and acknowledgement, audio, rematch and closed-table cleanup without a form'
ensure
  screen.close_covered_session
  clients.each(&:close)
  $lastactivecontrols = nil
end
