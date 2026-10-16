require_relative '../../support/background_help_game_screen'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/bot'

module DeathHitchStepLog
  def step_log; @step_log ||= []; end

  def step(dt, inputs: {}, aim_seat: nil)
    step_log << dt
    super
  end
end

def hitch_engine(**args)
  engine = GameRoomDeathmatch::Engine.new(**args)
  engine.singleton_class.prepend(DeathHitchStepLog)
  engine
end

FRAME = 0.04
SERVER_DELAY_FRAMES = 25

def advance_measured(h, engine, count)
  count.times do
    before = engine.step_log.length
    h.advance(1, seconds: FRAME)
    added = engine.step_log.drop(before)
    assert(added.length == 1 && (added.first - FRAME).abs < 1e-9,
      "A frame did not advance physics by exactly one normal step: #{added.inspect}")
  end
end

def winning_kill(h, killer, victim)
  engine = h.clients.fetch('Alice').engine
  engine.players.each_with_index do |player, seat|
    player.shield_left = 0.0
    player.x, player.y = 28.0, 4.0 + seat * 4 unless [killer, victim].include?(seat)
  end
  shooter, target = engine.players[killer], engine.players[victim]
  shooter.x, shooter.y, shooter.angle = 4.0, 4.0, 0.0
  target.x, target.y, target.health = 4.0, 8.0, 7
  assert(engine.command(killer, 'fire') && target.health.zero?, "Seat #{killer} did not make a real kill")
  engine.command(killer, 'fire_release')
end

h = DeathmatchClientTest::Harness.new(native: true, players: %w[Alice Bob Carol], viewers: %w[Alice Bob Carol],
  engine_factory: ->(**args) { hitch_engine(**args) })
begin
  h.advance(100, seconds: FRAME)
  host, guest = h.clients.values_at('Alice', 'Carol')
  engine = host.engine
  alice, bob, carol = engine.players
  engine.players.each { |player| player.shield_left = 0.0 }
  alice.x, alice.y, alice.angle = 4.0, 4.0, 0.0
  bob.x, bob.y, bob.health = 4.0, 8.0, 7
  carol.x, carol.y, carol.angle = 10.0, 4.0, 0.0
  h.surfaces['Carol'].controls[:forward] = 1
  advance_measured(h, engine, 5)
  h.surfaces['Alice'].controls[:fire] = true
  advance_measured(h, engine, 1)
  h.surfaces['Alice'].controls[:fire] = false
  assert(bob.health.zero? && host.context_data['deathmatch_kill'] == '1:0:1', 'Test did not produce an actual host kill')
  carol_y = carol.y
  SERVER_DELAY_FRAMES.times do
    advance_measured(h, engine, 1)
    assert(!host.paused && !guest.paused, 'Saving a kill froze the arena for every player')
  end
  assert(carol.y > carol_y + 1.0, 'A living player could not move while another death was saved')
  assert(host.context_data['deathmatch_kill'] == '1:0:1', 'The unsaved kill was lost or duplicated during play')
  h.commit_kill
  assert(host.context_data['deathmatch_kill'].nil? && h.replay.state[:scores] == [1, 0, 0], 'Durable kill was not retired exactly once')
  h.surfaces['Carol'].controls[:forward] = 0
  frames = 0
  until bob.health > 0
    advance_measured(h, engine, 1)
    frames += 1
    raise 'Victim did not respawn' if frames > 400
  end
  advance_measured(h, engine, 10)
  assert(!host.paused && engine.equal?(host.engine) && h.replay.state[:kill_sequence] == 1, 'Kill acknowledgement paused or restarted the arena')
  puts "PASS death, #{SERVER_DELAY_FRAMES}-frame kill save and respawn: every frame one #{(FRAME * 1000).round} ms physics step"
ensure
  h.close
end

[[{'frag_limit' => 2}, %w[Alice Bob Carol], nil, [[0, 1], [0, 2]], [2, 0, 0]],
  [{'frag_limit' => 2, 'mode' => 'team'}, %w[Alice Bob Carol Dave], [0, 1, 0, 1], [[0, 1], [2, 3]], [1, 0, 1, 0]]].each do |options, players, teams, kills, scores|
  h = DeathmatchClientTest::Harness.new(native: true, players: players, viewers: players, options: options,
    engine_factory: ->(**args) { hitch_engine(**args) })
  begin
    if teams
      h.replay.state[:teams] = teams
      h.refresh
    end
    h.advance(100, seconds: FRAME)
    host = h.clients.fetch('Alice')
    engine = host.engine
    winning_kill(h, *kills.first)
    advance_measured(h, engine, 5)
    assert(!host.paused && host.context_data['deathmatch_kill'] == "1:#{kills.first.join(':')}", 'An ordinary kill paused the arena')
    h.commit_kill
    advance_measured(h, engine, 3)
    winning_kill(h, *kills.last)
    h.advance(1, seconds: FRAME)
    steps = engine.step_log.length
    h.advance(5, seconds: FRAME)
    assert(host.paused && engine.step_log.length == steps && host.context_data['deathmatch_kill'] == "2:#{kills.last.join(':')}",
      "#{options['mode'] || 'deathmatch'}: the winning kill did not hold the arena until the result was saved")
    h.commit_kill
    assert(h.replay.state[:scores] == scores && host.context_data['deathmatch_kill'].nil?, 'The winning kill was not saved exactly once')
    h.replay.finished = true
    h.refresh
    h.advance(5, seconds: FRAME)
    assert(engine.step_log.length == steps, 'Physics continued after the saved winning kill')
    puts "PASS #{options['mode'] || 'deathmatch'}: ordinary kill keeps playing, real winning kill holds the arena until the result is saved"
  ensure
    h.close
  end
end

$mainthread = $currentthread = Thread.current
WALL = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

class DeathHitchAudio < DeathmatchClientTest::Audio
  attr_reader :silences
  def initialize; super; @silences = []; end
  def silence(preserve_death: false); @silences << $help_clock; end
end

module DeathHitchFrameLog
  def frame
    started = WALL.call
    super
  ensure
    ($death_hitch_frames ||= []) << [started, $help_clock, @paused, @engine.respond_to?(:step_log) ? @engine.step_log.length : nil]
  end
end
GameRoomDeathmatch::Client.prepend(DeathHitchFrameLog)

module DeathHitchSurfaceLog
  def initialize(*args, **options)
    $death_hitch_surfaces = $death_hitch_surfaces.to_i + 1
    super
  end
end
GameSurfaces::DeathmatchSurface.prepend(DeathHitchSurfaceLog)

game = GameRoomGames::Deathmatch.new
clients, audios, network = [], [], {}
game.define_singleton_method(:default_options) { super().merge('map' => 'arena') }
game.define_singleton_method(:build_client) do |program, **services|
  audio = DeathHitchAudio.new
  client = GameRoomDeathmatch::Client.new(program, self, clock: -> { $help_clock }, audio: audio,
    transport: services[:transport], engine_factory: ->(**args) { hitch_engine(**args) },
    channel_factory: ->(**args) { DeathmatchClientTest::Channel.new(network, **args) })
  clients << client
  audios << audio
  client
end
h, screen = screen_fixture(game, bots: 1)
armed_at = first_kill_at = finished_at = nil
held_field = nil
Form.driver = lambda do |form|
  client = clients.last
  engine = client&.engine
  next unless engine
  alice, bot = engine.players
  surface = screen.instance_variable_get(:@layout)&.surface
  held_field ||= surface&.fields&.first
  durable = client.instance_variable_get(:@replay)&.state&.[](:kill_sequence).to_i
  first_kill_at ||= $help_clock if engine.step_log && engine.players[0].deaths > 0
  if durable >= 2 && alice.health > 0
    finished_at ||= $help_clock
    screen.instance_variable_get(:@layout).back_button.trigger(:press) if $help_clock - finished_at > 1.0
    next
  end
  if alice.health > 0 && alice.shield_left.zero? && (armed_at.nil? || $help_clock - armed_at > 0.5)
    alice.x, alice.y, alice.health = 4, 5, 7
    bot.x, bot.y, bot.angle, bot.shield_left = 4, 2, 0, 0
    armed_at = $help_clock
  end
end
begin
  result = h.as('Alice') { screen.run }
  frames = $death_hitch_frames
  gaps = frames.each_cons(2).map { |a, b| [b[0] - a[0], b[1] > first_kill_at.to_f] }
  baseline = gaps.reject(&:last).map(&:first).max.to_f
  hitch = gaps.select(&:last).map(&:first).max.to_f
  after_kill = frames.each_cons(2).select { |a, b| b[1] > first_kill_at.to_f && a[3] && b[3] }
  stepped = after_kill.map { |a, b| [b[3] - a[3], b[2]] }
  engine = clients.last.engine
  steps = engine.step_log
  normal = steps.max_by { |dt| steps.count(dt) }
  assert(result == :back && h.replay('Alice').state[:kill_sequence] == 2, 'Screen did not save both real kills')
  assert(frames.none? { |_, at, paused| paused && first_kill_at && at > first_kill_at }, 'A durable kill paused the visible arena')
  assert(steps.all? { |dt| dt <= normal + 1e-9 }, "Physics skipped time around a kill: max #{steps.max} vs normal #{normal}")
  assert($death_hitch_surfaces == 1, "Each score change rebuilt the Deathmatch surface (#{$death_hitch_surfaces} surfaces)")
  late = audios.first.silences.select { |at| first_kill_at && at > first_kill_at && at < finished_at }
  assert(late.empty?, "A score refresh silenced the arena audio at #{late.inspect}")
  assert(screen.instance_variable_get(:@layout).surface.fields.first.equal?(held_field), 'A score refresh replaced the field that holds keys')
  assert(gaps.count { |gap| !gap.last } > 20 && after_kill.length > 20, 'The screen run did not measure frames before and after a kill')
  assert(stepped.all? { |count, paused| count == 1 && !paused }, "A visible frame after a kill skipped or repeated physics: #{stepped.reject { |count, paused| count == 1 && !paused }.first(3).inspect}")
  assert(steps.last(after_kill.length).all?(&:positive?), 'A visible frame after a kill advanced physics by zero time')
  assert(hitch <= baseline + 0.05 && hitch < 0.15, "Kills made the visible screen stall: #{(hitch * 1000).round(1)} ms after vs #{(baseline * 1000).round(1)} ms before")
  puts "PASS visible GameScreen: two durable kills, one surface, no audio silence, no pause, max frame gap #{(hitch * 1000).round(1)} ms after kills vs #{(baseline * 1000).round(1)} ms before"
ensure
  screen.close_covered_session rescue nil
  clients.each(&:close)
end
