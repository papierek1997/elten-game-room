require_relative '../support/ui'
require_relative '../support/tournament_local_workspace'
require EltenTestHost.file('src/eltenlink/error.rb')
require_relative '../../lib/tournaments/shared_hub'
include TournamentLocalWorkspaceSupport
include GameRoomTest::Assertions
sandbox do |c|
  tables=GameRoomTournaments::LocalTestTables.new(directory:File.join(c.directory,'table'),user:->{c.user},clock:->{c.now})
  make=->{GameRoomTournaments::ServerWorkspace.new(program:c.program,registry:GameRoomGames::CATALOG,user:->{c.user},alert:->(m){c.alerts<<m},clock:->{c.now},provider_factory:->{tables})}
  owner=make.call;c.now=150
  cfg=params(timezone:'UTC'); cfg[:draft]=cfg[:draft].merge('windows'=>[],'starts_at'=>0,'deadline_at'=>0)
  publication=owner.publish(**cfg);id=publication.fetch('evidence').fetch('canonical_id')
  assert_equal('confirmed',owner.invite_to_tournament(id,'Bob','open-invite')['status'])
  c.user='Bob';receiver=make.call;row=receiver.load.fetch('announcements').find{|r|r['__id']==id}
  screen=GameRoomTournaments::SharedHub.new(program:c.program,registry:GameRoomGames::CATALOG,user:->{c.user},alert:->(m){c.alerts<<m},confirm:->{true},clock:->{c.now})
  screen.instance_variable_set(:@workspace,receiver);c.alerts.clear;c.now=200
  screen.send(:decline_invitation,row)

  assert_equal(['Registration is closed.'],c.alerts)
  assert_equal('pending',receiver.load.fetch('invitations').first['status'])
end


puts 'PASS registration closed: one concrete explanation, not a second uncertain-write warning'
