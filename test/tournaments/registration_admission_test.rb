require_relative '../support/tournament_public_service'
require_relative '../../lib/tournaments/public_service'
include TournamentPublicServiceSupport
include GameRoomTest::Assertions

[:last_seat, :withdraw_during_start, :limit, :window, :notes].each do |scenario|
  sandbox do |c|
    c.actor = 'Owner'
    service = -> { c.service(journal: c.reopen_journal) }
    limit = [:last_seat, :withdraw_during_start].include?(scenario) ? 2 : 3
    args = params('tic_tac_toe', timezone: 'UTC')
    args[:draft].merge!('participant_limit'=>limit, 'starts_at'=>0, 'deadline_at'=>0, 'windows'=>[])
    publication = service.call.publish(**args)
    id = publication.dig('evidence', 'canonical_id')
    join = ->(name) { c.actor = name; service.call.join(tournament_id: id) }
    members = -> { service.call.list.fetch('members').map { |m| m['account'] }.sort }
    row = -> { service.call.list.fetch('announcements').fetch(0) }
    assert_equal('confirmed', join.call('Owner')['status'])
    if scenario == :last_seat
      c.before_insert = lambda do |table, values|
        next unless table == REG && values['kind'] == 'join'
        c.before_insert = nil
        assert_equal('confirmed', join.call('First')['status'])
        c.actor = 'Late'
      end
      lost = join.call('Late')
      assert_equal('full', lost['status'])
      assert_equal(%w[first owner], members.call)
      c.actor = 'First'
      assert_equal('confirmed', service.call.withdraw(tournament_id: id)['status'])
      c.actor = 'Late'
      assert_equal(lost, service.call.reconcile(operation_id: lost['id']))
      assert_equal(%w[owner], members.call, 'A refused attempt is not a waiting list')
      fresh = join.call('Late')
      assert_equal('confirmed', fresh['status'])
      assert(fresh['id'] != lost['id'])
      assert_equal(fresh['id'], join.call('Late')['id'])
      assert_equal(%w[late owner], members.call)
      next
    end
    assert_equal('confirmed', join.call('First')['status']) unless scenario == :window
    c.actor = 'Owner'
    generation = T::RegistrationProjection.publication_generation(row.call)
    c.now = 151
    c.before_insert = lambda do |table, values|
      next unless table == REG && values['kind'] == 'amendment'
      c.before_insert = nil
      if scenario == :withdraw_during_start
        c.actor = 'First'
        assert_equal('confirmed', service.call.withdraw(tournament_id: id)['status'])
      else
        assert_equal('confirmed', join.call('Third')['status'])
      end
      c.actor = 'Owner'
    end
    change = if scenario == :withdraw_during_start
      -> { service.call.change_phase(tournament_id: id, action: 'start', intent_id: 'start-race', expected_generation: generation) }
    else
      -> { service.call.edit_tournament(**args.merge(tournament_id: id, intent_id: 'edit-race',
        draft: args[:draft].merge('participant_limit'=>(scenario == :limit ? 2 : limit)),
        rules: 'Edited notes', registration_opens_at: scenario == :window ? 152 : 100, expected_generation: generation)) }
    end
    if scenario == :notes
      assert_equal('confirmed', change.call['status'])
      assert_equal('Edited notes', row.call['rules'])
    else
      2.times { assert_equal(:source_changed, assert_raises(T::PublicService::Error, &change).code) }
      assert_equal(generation, T::RegistrationProjection.publication_generation(row.call))
      assert(!T::TournamentTiming.started?(row.call, c.now))
    end
    assert_equal(scenario == :withdraw_during_start ? %w[owner] : (scenario == :window ? %w[owner third] : %w[first owner third]), members.call)
  end
end
puts 'PASS atomic tournament admission: last seat, explicit retry, departure during Start, conflicting limit/window edits, concurrent notes and read-only recheck'
