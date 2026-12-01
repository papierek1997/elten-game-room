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
