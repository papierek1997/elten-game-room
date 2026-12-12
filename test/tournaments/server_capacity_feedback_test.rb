require_relative '../support/binary_rules_load' if ARGV.first
require_relative '../support/tournament_local_workspace'
require_relative '../support/host_source'
require EltenTestHost.file('src/eltenlink/error.rb')
require_relative '../../lib/tournaments/server_workspace'
require_relative '../../lib/tournaments/server_schema'
include TournamentLocalWorkspaceSupport
include GameRoomTest::Assertions
T = GameRoomTournaments

column = T::ServerSchema::PROPOSED_TABLES.fetch('tournament_registrations').fetch('columns').fetch('amendment_json')
limit = Integer(column.delete_prefix('string:'))
assert_equal(limit, T::ServerCapacity::AMENDMENT_BYTES)
row = publication(draft: draft('tic_tac_toe').merge('windows'=>[], 'starts_at'=>0, 'deadline_at'=>0, 'participant_limit'=>2),
  rules: 'A', registration_policy: T::Publication::REGISTRATION_POLICY, registration_opens_at: 0, registration_closes_at: 0)
maximum = T::Publication::MAX_INTEGER
manual = row.merge('registration_opens_at'=>maximum, 'registration_closes_at'=>maximum,
  'schedule_json'=>JSON.generate(T::TournamentTiming.schedule(row).merge('starts_at'=>maximum)))
fit = 'A' * (limit - JSON.generate(manual).bytesize + 1)
assert_equal(limit, JSON.generate(manual.merge('rules'=>fit)).bytesize)
assert(T::ServerCapacity.validate_content!(row.merge('rules'=>fit), registry: GameRoomGames::CATALOG))
assert_equal(:server_trial_payload_limit, assert_raises(T::Publication::Invalid) {
  T::ServerCapacity.validate_content!(row.merge('rules'=>fit + 'A'), registry: GameRoomGames::CATALOG)
}.code)

sandbox do |c|
  tables = T::LocalTestTables.new(directory: File.join(c.directory, 'sdk-double'),
    user: -> { c.user }, clock: -> { c.now })
  build = -> do
    T::ServerWorkspace.new(program: c.program, registry: GameRoomGames::CATALOG,
      user: -> { c.user }, alert: ->(message) {
        assert_equal(c.ui_thread, Thread.current, 'Capacity feedback must remain on the UI thread')
        c.alerts << message
      }, clock: -> { c.now }, provider_factory: -> { tables })
  end
  owner = build.call
  # A legal notes field can still prevent opening, closing or starting:
  # the server stores an entire amended publication in a single column.
  ['x' * 2000, 'Ó' * 990, '"' * 910].each do |notes|
    assert(!owner.publish(**params('tic_tac_toe', timezone: 'UTC', rules: notes)),
      'Rejected before publication, not after a failed manual Start')
    assert_equal(:server_trial_payload_limit, owner.last_error.code)
    assert_equal([], owner.operations)
    c.alerts.clear
  end
  values = params(timezone: 'UTC')
  values[:draft] = values[:draft].merge('participant_limit' => 2)
  publication = owner.publish(**values)
  assert_equal('confirmed', publication['status'])
  id = publication['evidence']['canonical_id']
  c.user = 'Second'
  assert_equal('confirmed', build.call.join(id)['status'])
  assert_equal([], c.alerts)

  c.user = 'Third'
  excess = build.call
  assert_equal(nil, excess.join(id))
  assert_equal(:participant_limit_reached, excess.last_error.code)
  assert_equal(['The tournament is full.'], c.alerts)
  assert_equal([], excess.operations, 'Refused enrollment must not prepare a write')

  c.user = 'RealOwner'
  c.alerts.clear
  operations = owner.operations
  assert_equal(nil, owner.invite_to_tournament(id, 'Fourth', 'capacity-feedback-invitation'))
  assert_equal(:participant_limit_reached, owner.last_error.code)
  assert_equal(['The tournament is full.'], c.alerts)
  assert_equal(operations, owner.operations, 'Refused invitation must not prepare or append a write')
  assert_equal(2, owner.load['members'].size)
  assert_equal([], owner.load.fetch('invitations', []))

  # Publications from older builds remain visible and editable. A phase
  # button must not claim a write that can never fit the server column.
  manual = params('tic_tac_toe', timezone: 'UTC', rules: 'Ó' * 990)
  manual[:draft].merge!('windows'=>[], 'starts_at'=>0, 'deadline_at'=>0, 'participant_limit'=>2)
  old = T::Publication.from_draft(**manual.except(:intent_id), registry: GameRoomGames::CATALOG,
    publication_key: 'old-key', registration_policy: T::Publication::REGISTRATION_POLICY).to_row
  tables.insert_row(ANN, old)
  row = -> { owner.load['announcements'].find { |a| a['publication_key'] == 'old-key' } }
  old_id = row.call.fetch('__id')
  close = -> { owner.change_phase(tournament_id: old_id, action: 'close', intent_id: 'close-old',
    expected_generation: T::RegistrationProjection.publication_generation(row.call)) }
  assert_equal(nil, close.call)
  assert_equal(:server_trial_payload_limit, owner.last_error.code)
  assert_equal(operations, owner.operations)
  assert_equal(nil, owner.edit_tournament(**manual.merge(tournament_id: old_id, intent_id: 'shorten')))
  assert_equal(:server_trial_payload_limit, owner.last_error.code)
  assert_equal(operations, owner.operations)
  edited = owner.edit_tournament(**manual.merge(tournament_id: old_id, intent_id: 'shorten', rules: 'Short note'))
  assert_equal('confirmed', edited['status'])
  assert_equal('Short note', row.call['rules'])
  assert_equal('confirmed', close.call['status'])
end
puts 'PASS official workspace capacity feedback for excess enrollment and invitation; no attempted write'
