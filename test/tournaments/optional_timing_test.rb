require_relative '../support/tournament_public_service'
require_relative '../../lib/tournaments/public_service'
require_relative '../../lib/tournaments/tournament_lifecycle'
require_relative '../../lib/tournaments/server_match_window'
include TournamentPublicServiceSupport
include GameRoomTest::Assertions

sandbox do |c|
  owner = c.actor
  service = c.service
  params_for_game = params(draft: draft.merge('windows'=>[], 'starts_at'=>0, 'deadline_at'=>0),
    registration_opens_at: 100, registration_closes_at: 0, timezone: 'UTC')
  id = service.publish(**params_for_game).dig('evidence', 'canonical_id')
  phase = ->(action) {
    row = service.list['announcements'].first
    service.change_phase(tournament_id: id, action: action, intent_id: 'edge-' + action,
      expected_generation: T::RegistrationProjection.publication_generation(row))
  }
  c.actor = 'Guest'
  guest = c.service(journal: c.reopen_journal)
  c.before_insert = lambda do |name, values|
    next unless name == REG && values['kind'] == 'join'
    c.before_insert = nil
    c.actor = owner
    assert_equal('confirmed', phase.call('close')['status'])
    c.actor = 'Guest'
  end
  rejected = guest.join(tournament_id: id)
  assert_equal('outside_window', rejected['status'])
  assert_equal(rejected, guest.join(tournament_id: id))
  c.actor = owner
  assert_equal('confirmed', phase.call('open')['status'])
  c.actor = 'Guest'
  count = c.inserts.size
  assert_equal([], guest.list['members'])
  assert_equal(rejected, guest.reconcile(operation_id: rejected['id']))
  assert_equal(count, c.inserts.size, 'Reopening registration is not permission to automatically join')
  accepted = guest.join(tournament_id: id)
  assert_equal('confirmed', accepted['status'])
  assert(accepted['id'] != rejected['id'])
  assert_equal(accepted, guest.join(tournament_id: id))
  assert_equal('confirmed', c.service(journal: c.reopen_journal).join(tournament_id: id)['status'])
  assert_equal(count + 1, c.inserts.size)
end

sandbox do |c|
  owner = c.actor
  service = c.service
  params_for_game = params(draft: draft.merge('windows'=>[], 'starts_at'=>0, 'deadline_at'=>0),
    registration_opens_at: 100, registration_closes_at: 0, timezone: 'UTC')
  id = service.publish(**params_for_game).dig('evidence', 'canonical_id')
  c.now = 150
  c.actor = 'Guest'
  guest = c.service(journal: c.reopen_journal)
  c.before_insert = lambda do |name, values|
    next unless name == REG && values['kind'] == 'join'
    c.before_insert = nil
    c.actor = owner
    assert_equal('confirmed', service.edit_tournament(**params_for_game.merge(tournament_id: id, intent_id: 'delay', registration_opens_at: 180))['status'])
    c.actor = 'Guest'
  end
  rejected = guest.join(tournament_id: id)
  assert_equal('outside_window', rejected['status'])
  assert_equal(:not_open, assert_raises(T::PublicService::Error) { guest.join(tournament_id: id) }.code)
  c.now = 180
  count = c.inserts.size
  assert_equal([], guest.list['members'])
  assert_equal(rejected, guest.reconcile(operation_id: rejected['id']))
  assert_equal(count, c.inserts.size, 'Reopening registration is not permission to automatically join')
  accepted = guest.join(tournament_id: id)
  assert_equal('confirmed', accepted['status'])
  assert(accepted['id'] != rejected['id'])
  assert_equal(accepted, guest.join(tournament_id: id))
  assert_equal('confirmed', c.service(journal: c.reopen_journal).join(tournament_id: id)['status'])
  assert_equal(count + 1, c.inserts.size)
end

# Only new schedules are rejected. Reading a historical publication must not
# hide it, its results or games started under the previous rules.
timeline = draft.merge('windows'=>[], 'starts_at'=>200, 'deadline_at'=>201)
arguments = {registration_opens_at:100, registration_closes_at:0, timezone:'UTC'}
valid = publication(draft:timeline, **arguments)
[199, 200].each do |deadline|
  assert_equal(:deadline_before_start, assert_raises(T::Publication::Invalid) {
    publication(draft:timeline.merge('deadline_at'=>deadline), **arguments)
  }.code)
  history = valid.merge('__id'=>1,'__insertion_time'=>101,'__insertion_user'=>'Alice',
    'schedule_json'=>JSON.generate(T::TournamentTiming.schedule(valid).merge('deadline_at'=>deadline)))
  projected = T::Publication.project(rows:[history], registry:GameRoomGames::CATALOG, complete:true)
  assert_equal([], projected['diagnostics'])
  assert_equal(deadline, T::TournamentTiming.deadline_at(projected['announcements'].fetch(0)))
end

sandbox do |c|
  service=c.service
  owner=c.actor
  options=params(draft:draft.merge('windows'=>[],'starts_at'=>0,'deadline_at'=>200),
    registration_opens_at:0,registration_closes_at:0,timezone:'UTC')
  published=service.publish(**options)
  assert_equal('confirmed',published['status'])
  row=-> {service.list['announcements'].first}
  id=row.call['__id']
  phase=->(action,key) {service.change_phase(tournament_id:row.call['__id'],action:action,intent_id:key,
    expected_generation:T::RegistrationProjection.publication_generation(row.call))}
  assert_equal(:soon,T::TournamentLifecycle.classify(row.call,now:c.now)[:state])
  assert_equal('confirmed',service.register_creator(publication_record:published)['status'])
  c.actor='Guest'
  guest=c.service(journal:c.reopen_journal)
  assert_equal(:not_open,assert_raises(T::PublicService::Error){guest.join(tournament_id:id)}.code)
  c.actor=owner
  c.now+=10
  phase.call('open','open-one')
  c.actor='Guest'
  c.now+=1
  assert_equal('confirmed',guest.join(tournament_id:id)['status'])
  c.actor=owner
  c.now+=1
  closed=phase.call('close','close-one')
  assert_equal('confirmed',closed['status'])
  assert_equal(:waiting,T::TournamentLifecycle.classify(row.call,now:c.now)[:state])
  # A raw late join is retained as rejected evidence, not revived by reopening.
  late={'tournament_id'=>id,'operation_key'=>'late-join','kind'=>'join'}
  # Use the gateway's own insert path for authentic fixture metadata.
  c.actor='Late'
  c.gateway.append('tournament_registrations',late.reject{|key,_|key.start_with?('__')})
  c.actor=owner
  c.now+=1
  phase.call('open','open-two')
  assert_equal(2,service.list['members'].size,'Reopening lost old members or revived a rejected join')
  c.now=400
  started=phase.call('start','start-one')
  assert_equal('confirmed',started['status'])
  current=row.call
  lifecycle=T::TournamentLifecycle.classify(current,now:c.now)
  assert_equal(:running,lifecycle[:state])
  assert_equal(true,lifecycle[:overdue],'The deadline must not invent a sporting result')
  reference={'author'=>owner,'publication_key'=>current['publication_key']}
  candidate=service.schedule_candidate(publication_ref:reference).to_h
  assert_equal(2,candidate['roster'].size)
  assert_equal(:deadline_passed,assert_raises(T::Publication::Invalid) {
    T::ServerMatchWindow.current(candidate,500,deadline_at:T::TournamentTiming.deadline_at(current))
  }.code)
  count=c.inserts.size
  assert_equal('confirmed',service.change_phase(tournament_id:current['__id'],action:'start',intent_id:'start-one',
    expected_generation:T::RegistrationProjection.publication_generation(current))['status'])
  assert_equal(count,c.inserts.size,'Repeated Start appended again')
  assert_equal(:tournament_started,assert_raises(T::PublicService::Error){phase.call('open','after-start')}.code)
  assert_equal('confirmed',service.delete_tournament(tournament_id:current['__id'],intent_id:'cancel')['status'])
  assert_equal([],service.list['announcements'])
end

sandbox do |c|
  service=c.service
  service.publish(**params(draft:draft.merge('windows'=>[],'starts_at'=>200,'deadline_at'=>0),
    registration_opens_at:100,registration_closes_at:0,timezone:'UTC'))
  row=service.list['announcements'].first
  assert_equal(:registration,T::TournamentLifecycle.classify(row,now:199)[:state])
  assert_equal(:running,T::TournamentLifecycle.classify(row,now:200)[:state])
  assert_equal(true,T::TournamentTiming.registration_closed?(row,200))
  assert_equal(nil,T::TournamentLifecycle.ending_at(row))
  assert_equal(200,T::TournamentLifecycle.next_change(row,now:199))
  assert_equal(nil,T::TournamentLifecycle.next_change(row,now:200))
end
puts 'PASS optional timeline: manual/scheduled phases, historical joins, reopen, expired entry refusal without results, stable start, cancellation'
