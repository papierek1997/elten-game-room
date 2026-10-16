require_relative '../../support/ui'
require_relative '../../../lib/game_surfaces'
require_relative '../../support/session_runner'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/game_screen'

FormTimer = EltenAPI::Controls::FormTimer unless defined?(FormTimer)
$game_room_test_user = 'Alice'
game = GameRoomGames::Deathmatch.new
h = NativeRoomHarness.new(game: game, users: %w[Alice Bob], options: game.normalize_options('map' => 'arena'))
h.start
repository = h.repositories.fetch('Alice')
runner = runner_for(h, 'Alice', covered: -> { false })
step(h, runner)
before = repository.snapshot_for(h.session)
sync = GameRoomSync::Controller.new(transport: h.transports['Alice'],
  table_id: h.table['__id'], session_id: h.session['__id'])
screen = GameScreen.new(program: ProgramDouble.new(h.broker.endpoint('Alice')),
  repository: repository, game: game, session: before.session, table: h.table.merge('private' => true),
  table_owner: 'Alice', synchronizer: sync,
  game_services: {transport: h.transports['Alice']},
  room_snapshot_provider: -> { LobbyRepository::TableSnapshot.new(**h.transports['Alice'].room_snapshot(h.table)) })
screen.instance_variable_set(:@session_runner, runner)
screen.instance_variable_set(:@room_snapshot, runner.presentation_snapshot.room)
replay = game.replay(before.session, before.events, repository)
wait = GameScreen::WaitState.new(replay: replay, revision: repository.events_revision(before.events), action: :check_signal)
client, services = nil, nil
network = {}
game.define_singleton_method(:build_client) do |program, **received|
  services = received
  client = GameRoomDeathmatch::Client.new(program, self,
    audio: DeathmatchClientTest::Audio.new, transport: received[:transport],
    channel_factory: ->(**args) { DeathmatchClientTest::Channel.new(network, **args) })
end
begin
  assert(screen.send(:start_game_client), 'Deathmatch client did not start through the shared screen')
  assert(services[:presentation_busy].respond_to?(:call), 'Main presentation hook was dropped')
  assert_equal(h.transports['Alice'], services[:transport])
  assert_equal(true, client.instance_variable_get(:@private_table))

  layout = screen.send(:prepare_action_view, replay).layout
  field = layout.surface
  layout.form.index = layout.form.fields.index(layout.chat)
  layout.chat.set_text('Keep my chat draft')
  screen.send(:remember_layout_position)
  screen.send(:publish_session_view, replay, field)
  prior_view = runner.instance_variable_get(:@view)
  h.write('Alice', [GameRoomGames::EventCommand.new(action: 'dm_kill', value: '1:0:1')])
  step(h, runner)
  assert_equal([1, 0], runner.presentation_snapshot.replay.state[:scores])
  original = EltenAPI::Tasks.method(:run)
  begin
    EltenAPI::Tasks.define_singleton_method(:run) { |**_options| raise 'Redundant foreground network task' }
    assert(screen.send(:handle_signal_wait, wait, layout), 'Accepted kill did not wake the foreground')
    payload = screen.send(:fetch_game_payload)
  ensure
    EltenAPI::Tasks.define_singleton_method(:run, original)
  end
  assert_equal(prior_view, runner.instance_variable_get(:@view), 'Read acknowledged a view before rendering')
  snapshot, room = payload
  current = game.replay(snapshot.session, snapshot.events, repository)
  screen.instance_variable_set(:@session, snapshot.session)
  screen.instance_variable_set(:@room_snapshot, room)
  rendered = screen.send(:prepare_action_view, current).layout
  screen.send(:publish_session_view, current, rendered.surface)
  assert_equal('Keep my chat draft', rendered.chat.text)
  assert_equal([:chat, 0], rendered.focus_location)
  assert(field.equal?(rendered.surface), 'Refreshing a kill replaced the realtime arena control')
  assert_equal([1, 0], rendered.surface.spec.scores)
  assert(screen.send(:start_game_client), 'Existing client failed the same-session check')
  assert(client.equal?(screen.instance_variable_get(:@game_client)), 'Refreshing a kill restarted the client')
  assert_raises(GameRoomSessionRunner::StaleView) do
    h.as('Alice') { runner.submit(session: before.session, replay: replay, selection: {}, actor: 'Alice') }
  end
  puts 'PASS Deathmatch foreground: confirmed kill, no redundant read, stable client/arena, preserved chat, stale-view guard'
ensure
  client&.close
  runner.close
  h.as('Alice') { h.view('Alice')&.close }
end
