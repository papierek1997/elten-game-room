require_relative '../support/tournament_public_service'
require_relative '../../lib/tournaments/public_service'
include TournamentPublicServiceSupport
include GameRoomTest::Assertions

# Fail between local preparation and the claim that authorizes one insert.
[:interrupted, :concurrent_claim, :concurrent_prepare, :already_claimed].each do |scenario|
  sandbox do |c|
    options = params('tic_tac_toe', timezone: 'UTC')
    options[:draft].merge!('participant_limit'=>2, 'windows'=>[], 'starts_at'=>0, 'deadline_at'=>0)
    id = c.service.publish(**options).dig('evidence', 'canonical_id')
    first = c.journal.method(:prepare)
    c.journal.define_singleton_method(:prepare) do |**args|
      first.call(**args).tap { raise IOError, 'interrupted before claim' }
    end
    assert_raises(IOError) do
      c.service.edit_tournament(**options.merge(tournament_id: id, intent_id: 'edit', rules: 'First edit'))
    end
    journal = c.reopen_journal
    old = journal.find(kind: 'amendment', intent_id: 'edit')
    assert_equal('prepared', old['status'])
    assert_equal(1, c.inserts.length)
    replacement = -> { c.service(journal: journal).delete_tournament(tournament_id: id, intent_id: 'cancel') }
    case scenario
    when :interrupted
      assert_equal('confirmed', replacement.call['status'])
      assert_equal(nil, c.journal.claim(old['id']), 'Stale worker cannot claim a replaced change')
      assert_equal(2, c.inserts.length)
      assert_equal('cancellation', c.inserts.last[1]['kind'])
    when :concurrent_prepare
      original = journal.method(:prepare)
      journal.define_singleton_method(:prepare) do |**args|
        other = c.reopen_journal
        other.prepare(**args.merge(intent_id: 'another-cancel'))
        original.call(**args)
      end
      assert_equal(:pending_operation, assert_raises(T::PublicService::Error, &replacement).code)
      assert_equal(1, c.inserts.length)
      assert_equal('prepared', journal.find(kind: 'cancellation', intent_id: 'another-cancel')['status'])
      assert_equal(nil, journal.find(kind: 'cancellation', intent_id: 'cancel'))
      next
    when :concurrent_claim
      original = journal.method(:prepare)
      journal.define_singleton_method(:prepare) do |**args|
        c.journal.claim(old['id'])
        original.call(**args)
      end
      assert_equal(:pending_operation, assert_raises(T::PublicService::Error, &replacement).code)
    else
      journal.claim(old['id'])
      assert_equal(:pending_operation, assert_raises(T::PublicService::Error, &replacement).code)
    end
    unless scenario == :interrupted
      assert_equal(1, c.inserts.length, 'Never repeat a possibly sent operation')
      assert_equal('attempted', c.reopen_journal.fetch(old['id'])['status'])
      assert_equal(nil, journal.find(kind: 'cancellation', intent_id: 'cancel'))
    end
  end
end
puts 'PASS an interrupted publication change does not block a new explicit action; claims win races'
