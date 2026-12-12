require_relative '../support/ui'
require_relative '../support/tournament_local_workspace'
require_relative '../support/tournament_server_plan_table'
require EltenTestHost.file('src/eltenlink/error.rb')
require_relative '../../lib/tournaments/shared_hub'
include TournamentLocalWorkspaceSupport
include GameRoomTest::Assertions

sandbox do |c|
  t=GameRoomTournaments
  c.now=150
  tables=t::LocalTestTables.new(directory:File.join(c.directory,'tables'),user:->{c.user},clock:->{c.now})
  plans=TournamentServerPlanTableSupport::Table.new(user:->{c.user})
  provider=Object.new
  provider.define_singleton_method(:fetch){|name|name=='tournament_plan_documents' ? plans : tables.fetch(name)}
  provider.define_singleton_method(:available?){true}
  alert=->(m){c.alerts<<m}
  common={program:c.program,registry:GameRoomGames::CATALOG,user:->{c.user},alert:alert,clock:->{c.now}}
  workspace=->{t::ServerWorkspace.new(**common,provider_factory:->{provider})}
  owner=workspace.call
  hub=t::SharedHub.new(**common,confirm:->(*){true})
  hub.instance_variable_set(:@workspace,owner)
  config=params(timezone:'UTC')
  config[:draft]=config[:draft].merge('windows'=>[],'starts_at'=>0,'deadline_at'=>0)
  id=owner.publish(**config).fetch('evidence').fetch('canonical_id')
  row=->(snapshot){snapshot.fetch('announcements').find{|r|r['__id']==id}}
  generation=t::RegistrationProjection.method(:publication_generation)
  original=row.call(owner.load)
  rules = t::PublicText.new(registry: GameRoomGames::CATALOG, mode_label: owner.mode_label,
    actor: owner.actor, local_time: ->(at) { Time.at(at).utc })
  [ [0, 0, 'Organizer decides'], [0, 240, '1970-01-01 00:04:00 +00:00'],
    [180, 240, '1970-01-01 00:03:00 +00:00'] ].each do |closing, start, label|
    schedule = t::TournamentTiming.schedule(original).merge('starts_at'=>start)
    sample = original.merge('registration_closes_at'=>closing, 'schedule_json'=>JSON.generate(schedule))
    line = rules.description(sample, owner.load).split("\r\n").find { |v| v.start_with?('Registration closes:') }
    assert_equal("Registration closes: #{label}", line)
  end
  c.alerts.clear
  hub.send(:change_phase,original,'start')
  assert_equal(['There are not enough participants to start this tournament.'],c.alerts)
  assert_equal('confirmed',owner.change_phase(tournament_id:id,action:'close',intent_id:'other-close',
    expected_generation:generation.call(original)).fetch('status'))
  c.alerts.clear
  hub.send(:delete_tournament,original)
  assert_equal(['The tournament changed. Refresh and choose the action again.'],c.alerts)
  assert_equal('confirmed',owner.change_phase(tournament_id:id,action:'open',intent_id:'other-open',
    expected_generation:generation.call(row.call(owner.load))).fetch('status'))

  # Editing the date back to a manual closing restores an earlier content
  # generation. It is not a request to show the first closure's receipt.
  schedule = config.merge(tournament_id:id, registration_opens_at:120, registration_closes_at:0)
  assert_equal('confirmed', owner.edit_tournament(**schedule.merge(intent_id:'first-schedule'))['status'])
  opened = row.call(owner.load)
  hub.send(:change_phase, opened, 'close')
  assert_equal(150, row.call(owner.load)['registration_closes_at'])
  restored = owner.edit_tournament(**schedule.merge(intent_id:'edit-reopen'))
  assert_equal('confirmed', restored && restored['status'])
  assert_equal(opened.slice(*t::Publication::COLUMNS), row.call(owner.load).slice(*t::Publication::COLUMNS))
  assert_equal(generation.call(opened), generation.call(row.call(owner.load)))
  c.now = 180
  c.alerts.clear
  hub.send(:change_phase, row.call(owner.load), 'close')
  assert_equal(['Tournament updated.'], c.alerts)
  assert_equal(180, row.call(owner.load)['registration_closes_at'], 'A previous identical setup swallowed the second close')
  # Server received the request, but the client has neither a receipt nor
  # an observable row yet. A second click must not send a duplicate.
  assert_equal('confirmed', owner.edit_tournament(**schedule.merge(intent_id:'retry-open'))['status'])
  pending = []
  write = tables.method(:insert_row)
  tables.define_singleton_method(:insert_row) do |name, values|
    pending << [name, values]
    nil
  end
  c.now = 185
  c.alerts.clear
  2.times { hub.send(:change_phase, row.call(owner.load), 'close') }
  assert_equal(1, pending.length)
  assert_equal(['The change could not be confirmed. Refresh to check its status.',
    'An earlier tournament change is not confirmed. Check Operations before making another change.'], c.alerts)
  tables.define_singleton_method(:insert_row, write)
  write.call(*pending.first)
  receipt = owner.operations.find { |op| op['status'] == 'attempted' && op['kind'] == 'amendment' }
  assert_equal('confirmed', owner.reconcile(receipt.fetch('id'))['status'])
  assert_equal(185, row.call(owner.load)['registration_closes_at'])
  assert_equal('confirmed', owner.edit_tournament(**schedule.merge(intent_id:'reopen-again'))['status'])
  c.now = 190
  c.alerts.clear
  hub.send(:change_phase, row.call(owner.load), 'close')
  assert_equal(['Tournament updated.'], c.alerts)
  assert_equal(190, row.call(owner.load)['registration_closes_at'], 'A receipt checked in Operations cannot close the next enrollment')
  hub.send(:change_phase, row.call(owner.load), 'open')
  c.alerts.clear
  c.user='Bob';bob=workspace.call
  preview=->(withdraw=bob.method(:withdraw)) do
    state=bob.load
    t::PublicPreview.new(program:c.program,registry:GameRoomGames::CATALOG,publication:row.call(state),snapshot:state,
      load:bob.method(:load),join:bob.method(:join),withdraw:withdraw,alert:alert,mode_label:bob.mode_label,actor:bob.actor,clock:->{c.now})
  end
  preview.call.perform(:join)
  c.alerts.clear
  preview.call(->(_){ {'status'=>'attempted'} }).perform(:withdraw)
  assert_equal(['Withdrawal not confirmed. Check Operations before trying again.'],c.alerts)
  stale=preview.call
  c.user='RealOwner'
  c.alerts.clear
  # A confirmed departure just before the Start write invalidates that exact
  # roster. It does not change the publication generation used by this hub.
  insert = tables.method(:insert_row)
  race = true
  tables.define_singleton_method(:insert_row) do |name, values|
    if race && values['kind'] == 'amendment'
      race = false
      begin
        c.user = 'Bob'
        insert.call(REG, t::RegistrationProjection.withdrawal_values(tournament_id: id, operation_key: 'left-at-start'))
      ensure
        c.user = 'RealOwner'
      end
    end
    insert.call(name, values)
  end
  hub.send(:change_phase,row.call(owner.load),'start')
  assert_equal(['The tournament changed. Refresh and choose the action again.'], c.alerts)
  c.user='Bob'
  assert_equal('confirmed', bob.join(id)['status'])
  c.user='RealOwner'
  c.alerts.clear
  hub.send(:change_phase,row.call(owner.load),'start')
  assert_equal(['Tournament updated.'],c.alerts)
  c.user='Bob'
  c.alerts.clear
  stale.perform(:withdraw)
  assert_equal(['Registration is closed.'],c.alerts)
  snapshot=bob.load
  text=t::PublicText.new(registry:GameRoomGames::CATALOG,mode_label:bob.mode_label,actor:bob.actor)
  assert(text.members(row.call(snapshot),snapshot).any?{|m|m['account']=='bob'},'A denied withdrawal removed the participant')
  c.user='RealOwner'
  c.alerts.clear
  hub.send(:delete_tournament,row.call(owner.load))
  assert_equal(['Tournament cancelled.'],c.alerts)
end
puts 'PASS tournament actions: one precise refusal, separate uncertain receipt, normal confirmations and unchanged membership'
