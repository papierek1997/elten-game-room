require_relative '../../support/background_help_game_screen'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/bot'
module EltenAPI::UI
  def loop_update; :host; end
end
class LMSCoveredScene
  include EltenAPI::UI
end
$mainthread = $currentthread = Thread.current
scene = LMSCoveredScene.new
game = GameRoomGames::Deathmatch.new
clients, audios, network, announcements = [], [], {}, []
game.define_singleton_method(:default_options) { super().merge('mode' => 'lms', 'round_limit' => 5, 'map' => 'arena') }
game.define_singleton_method(:build_client) do |program, **services|
  audio = DeathmatchClientTest::Audio.new
  client = GameRoomDeathmatch::Client.new(program, self, clock: -> { $help_clock }, audio: audio,
    transport: services[:transport], channel_factory: ->(**args) { DeathmatchClientTest::Channel.new(network, **args) })
  client.define_singleton_method(:announce_progress) { |text, **_args| announcements << text }
  clients << client
  audios << audio
  client
end
h, screen = screen_fixture(game, bots: 1)
$lastactivecontrols = [Object.new]
h.as('Alice') { screen.start_covered_session(covered: -> { true }, activity_cursor: 0) }
runner = screen.instance_variable_get(:@session_runner)
wait = ->(&condition) do
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
  until condition.call
    raise 'Covered LMS did not progress' if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
    $help_clock += 0.016
    scene.send(:loop_update)
    error = runner.take_error
    raise error if error
    sleep 0.001
  end
end
begin
  wait.call { clients.first.engine }
  client = clients.first
  3.times do |index|
    wait.call { client.engine.players[0].health > 0 }
    victim, bot = client.engine.players
    victim.x, victim.y, victim.health, victim.shield_left = 4, 5, 7, 0
    bot.x, bot.y, bot.angle, bot.shield_left = 4, 2, 0, 0
    wait.call { h.replay('Alice').state[:kill_sequence] == index + 1 }
    assert(h.replay('Alice').state[:lives][0] == 2 - index, 'Covered bot kill did not consume one life')
  end
  wait.call { h.replay('Alice').state[:round_phase] == :intermission && client.instance_variable_get(:@round_restart_at) }
  assert(h.replay('Alice').state[:round_scores] == [0, 1], 'Bot did not win the round')
  assert(client.engine.players[0].health == 0, 'Eliminated human respawned in intermission')
  before = client.engine
  deadline = client.instance_variable_get(:@round_restart_at)
  $help_clock = deadline - 0.05
  scene.send(:loop_update)
  assert(h.replay('Alice').state[:round] == 1, 'Background restart was early')
  $help_clock = deadline
  wait.call { h.replay('Alice').state[:round] == 2 && !client.engine.equal?(before) }
  assert(h.replay('Alice').state[:lives] == [3, 3] && client.engine.players.all? { |p| p.health == 100 }, 'Background round did not reset both players')
  assert(screen.instance_variable_get(:@layout).nil?, 'Background LMS created a form')
  assert(announcements.count('Round 1 started. Everyone has 3 lives.') == 1, 'Missing/repeated initial background announcement')
  assert(audios.first.updates.any? { |snapshot, _, _| snapshot['k'] == 3 }, 'Covered LMS stopped publishing audio')
  assert(h.events('Alice').count { |event| event['action'] == 'dm_round_start' } == 1, 'Background start duplicated')
  puts 'PASS covered GameScreen + real managed SessionRunner + bot Engine: three lives, elimination, round award, ten-second restart and audio data without a game form or speech completion callback'
ensure
  screen.close_covered_session
  clients.each(&:close)
  $lastactivecontrols = nil
end
