require_relative '../support/tournament_individual_ui'
require_relative '../../lib/tournaments/local_individual_execution_screen'
I = TournamentIndividualUI
T = GameRoomTournaments
include GameRoomTest::Assertions
groups = ARGV.include?('--groups') || ARGV.include?('--legacy-groups')
state = I.fixture(names: %w[Alpha Beta Gamma Delta], format: groups ? 'groups_knockout' : 'round_robin',
  group_advancement: ARGV.include?('--groups') ? T::GroupAdvancement::AUTOMATIC : nil)
match_count = groups ? 4 : 12
owner = -> { I::F::OWNER }
session = T::LocalReadinessSession.new
session.choose_actor('Organizator')
workspace = T::LocalWorkspace.new(program: state[:program], registry: GameRoomGames::CATALOG,
  user: owner, actor: 'Organizator', alert: ->(message) { raise message }, clock: -> { state[:now] })
entry = T::EntryContext.new(program: state[:program], runtime: state[:program].class.app_runtime,
  owner_reader: owner, actor: 'Organizator', account_events: session.actor_events)
args = {publication_ref: state[:reference], context: entry, lease: entry.capture, session: session}
unless groups
  I.lose_next_plan_reply(workspace)
  uncertain = workspace.tournament_overview(**args)
  assert_equal(:uncertain, uncertain[:state])
end
first = workspace.tournament_overview(**args)
assert_equal(:confirmed, first[:state])
assert_equal(1, first[:rows].size)
record = first[:rows].first['record']
intent = record['preview']['intent_id']
assert_equal(uncertain[:intent_id], intent) unless groups
dispatch_path = File.join(state[:plans], 'individual-v1/execution-v1/state.json')
limit = -> { JSON.parse(File.read(dispatch_path))['dispatch']['policies'].fetch(intent)['max_tables'] }
assert_equal(3, limit.call)
connection = workspace.individual_connection(context: entry, lease: entry.capture, session: session)
begin
  connection.plan_dispatch_configure(intent_id: intent, max_tables: 2)
ensure
  connection.close
end
assert_equal(match_count, record['evidence']['plan']['matches'].size)
assert_equal(4, first[:rows].first['progress']['standings'].size)
second = workspace.tournament_overview(**args)
assert_equal(record, second[:rows].first['record'])
assert_equal(2, limit.call)
assert_equal(1, I.with_connection(state, 'Alpha') { |connection| connection.tournament_catalog(publication_ref: state[:reference]).size })
assert_equal(match_count, I.with_connection(state, 'Observer') { |connection| connection.tournament_catalog(publication_ref: state[:reference]).first['progress']['matches'].size })
assert_equal(2, record['preview']['source']['candidate']['groups'].size) if groups
begin
  # A separate publication invalidates the original authorization, not
  # the right to see prior results or the organizer's chosen table limit.
  state[:now] = 150
  draft = {'name'=>'Unrelated', 'game_id'=>'tic_tac_toe', 'game_options'=>{},
    'format'=>'round_robin', 'rematch'=>false, 'players_per_match'=>2,
    'pairing'=>'all_combinations', 'participants'=>[],
    'windows'=>[{'date'=>'2026-10-15', 'start'=>'12:00', 'end_date'=>'2026-10-15', 'end'=>'21:00'}]}
  assert_equal('confirmed', workspace.publish(draft: draft, intent_id: 'other-overview', rules: 'Local test',
    registration_opens_at: 100, registration_closes_at: 200, timezone: workspace.timezone)['status'])
  state[:now] = 201
  changed = workspace.tournament_overview(**args)
  assert_equal(:confirmed, changed[:state], changed[:reason].inspect)
  assert_equal(record, changed[:rows].first['record'])
  assert_equal(:source_changed, changed.dig(:phase_transition, :transitions, 0, :reason)) if groups
  assert_equal(2, limit.call)
  connection = workspace.individual_connection(context: entry, lease: entry.capture, session: session)
  begin
    old_error = assert_raises(T::Publication::Invalid) { connection.plan_readback(intent_id: intent) }
    assert_equal(:source_changed, old_error.code)
    preview = connection.plan_preview(publication_ref: state[:reference],
      base_seats: record['preview']['base_seats'], intent_id: 'accepted-again')
    assert_equal(record, connection.plan_accept(preview: preview))
    catalog = connection.catalog
    controller = T::LocalIndividualEntry.new(workspace: workspace, context: entry, session: session)
    controller.adopt(catalog, selected_id: intent)
    assert_equal(intent, controller.view[:selected_id])
    assert_equal('accepted-again', controller.view[:tournaments].first['acceptance_id'])
    screen = T::LocalIndividualExecutionScreen.allocate
    screen.instance_variable_set(:@controller, controller)
    %i[@tournaments @matches @windows].each do |field|
      screen.instance_variable_set(field, EltenAPI::Controls::ListBox.new(['First'], quiet: true))
    end
    selection = screen.send(:selectors).fetch(:intent_id)
    assert_equal('accepted-again', selection)
    assert_equal(intent, screen.send(:selected_id))
    assert_equal(record, connection.plan_readback(intent_id: selection))
    assert_raises(T::Publication::Invalid) { connection.plan_readback(intent_id: intent) }
  ensure
    connection.close
  end
  refreshed = workspace.tournament_overview(**args)
  assert_equal(:confirmed, refreshed[:state])
  assert_equal(:group_stage_incomplete, refreshed.dig(:phase_transition, :transitions, 0, :reason)) if groups
  assert_equal(2, limit.call)
end
puts "PASS four players: #{match_count} automatic return matches, standings and stable repeated overview"
entry.close
session.close
state[:program].finalize
state[:program].class.app_runtime.close
