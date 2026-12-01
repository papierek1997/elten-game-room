require_relative '../support/tournament_local_workspace'
require_relative '../support/tournament_notice_worker'
require_relative '../support/host_source'
require EltenTestHost.file('src/eltenlink/error.rb')
require_relative '../../lib/tournaments/server_coordination'
include TournamentLocalWorkspaceSupport
include GameRoomTest::Assertions

sandbox do |c|
  t=GameRoomTournaments
  now=150;args=params('tic_tac_toe',timezone:'UTC',registration_closes_at:0)
  args[:draft]=args[:draft].merge('windows'=>[],'starts_at'=>210,'deadline_at'=>0)
  rows=70.times.map do |i|
    t::Publication.from_draft(**args.except(:intent_id),registry:GameRoomGames::CATALOG,publication_key:"scheduled-#{i}").to_row.merge(
      '__id'=>i+1,'__insertion_user'=>c.user,'__insertion_time'=>120)
  end
  ref=->(row){t::ServerCoordination.reference({'author'=>row.fetch('__insertion_user'),'publication_key'=>row.fetch('publication_key')})}
  by_ref=rows.to_h{|row|[ref.call(row),row]}
  workspace=Object.new
  workspace.define_singleton_method(:read_operation){|&b|b.call}
  workspace.define_singleton_method(:directory_on_worker){{'announcements'=>rows,'members'=>[]}}
  workspace.define_singleton_method(:notification_context_on_worker){|publication_ref:|{'publication'=>by_ref.fetch(publication_ref),'people'=>[c.user.downcase],'senders'=>[c.user.downcase],'members'=>[]}}
  workspace.define_singleton_method(:coordination_view_on_worker){|publication_ref:|{'candidate'=>{'format'=>'round_robin'},'results'=>{'completed'=>false},'phase_history'=>[]}}
  received=[];worker=TournamentNoticeTestWorker.new
  coord=t::ServerCoordination.new(workspace:workspace,user:->{c.user},clock:->{now},worker:worker,wake:->(*){},started:->(r){received<<r})
  2.times{coord.bootstrap;3.times{coord.tick}}
  assert_equal([],received)
  # Editing a known date must not leave the old wake in the queue.
  delayed=rows.last;delayed['schedule_json']=JSON.generate(JSON.parse(delayed['schedule_json']).merge('starts_at'=>310))
  coord.bootstrap;3.times{coord.tick};now=211
  100.times{coord.tick}
  assert_equal(by_ref.keys.take(69),received)
  now=310;10.times{coord.tick}
  assert_equal(by_ref.keys,received)
  coord.bootstrap;100.times{coord.tick}
  assert_equal(by_ref.keys,received,'Restarting directory observation re-dispatched already confirmed starts')
  assert_equal(nil,coord.last_error)
  # The limit for unsolicited requests remains distinct from scheduled work.
  assert_equal(64,by_ref.keys.count{|key|coord.changed(key)})
  assert(coord.changed(by_ref.keys.first))
  assert(!coord.changed(by_ref.keys.last))
ensure
  coord&.close
end
puts 'PASS simultaneous tournament starts beyond the intake limit: rescheduling, receipt retention, bounded wake queue'
