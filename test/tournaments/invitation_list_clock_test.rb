require_relative '../support/tournament_control_callbacks'
require_relative '../support/tournament_public_ui'
require_relative '../../lib/tournaments/tournament_invitation_screen'
include GameRoomTest::Assertions
GameRoomLocalization.boot(settings:{'interface_language'=>'en','known_languages'=>['en']})
row=TournamentPublicUI.publication
actor=row.fetch('__insertion_user'); alerts=[];loads=0
owner=GameRoomTournaments::Dialogs::Owner.new(->{actor},->(m){alerts<<m})
entries=%w[Bob Carol].each_with_index.map{|name,i|{'tournament_id'=>row.fetch('__id'),'username'=>name,'account'=>name.downcase,'status'=>i.zero? ? 'pending' : 'declined','resolved'=>false}}
workspace=Object.new;workspace.define_singleton_method(:load){loads+=1;{'announcements'=>[row],'members'=>[],'invitations'=>entries}}
program=Class.new{def self.tournament_view_revision(*);1;end}.new
clock=199
screen=GameRoomTournaments::TournamentInvitationScreen.new(program:program,owner:owner,workspace:workspace,publication:row,clock:->{clock})
driver=TournamentControlCallbacks.new
driver.step('Invited users') do |form|
  list=form.fields.first
  assert_equal(['Bob — Pending','Carol — Declined'],list.options)
  list.index=1
  update=form.instance_variable_get(:@hub_update)
  20.times { update.call }
  assert_equal(1,loads,'An idle tick before deadline must not repeatedly read the tables')
  clock=200
  10.times { update.call }

  assert_equal(['Carol — Declined'],list.options)
  assert_equal(1,loads,'An already known deadline must not poll the tables')
  assert_equal('Carol — Declined',list.options[list.index],'The remaining participant lost selection')
  assert_equal(list,form.fields[form.index],'The expiry must not move focus outside the list')
  assert_equal(1,loads,'An elapsed local deadline caused a second remote read')
  screen.send(:refresh)
  assert_equal(['Carol — Declined'],list.options)
  form.cancel_button.press
end
screen.run;driver.finish;assert_equal([],alerts)


puts 'PASS visible pending invitation expires silently without polling and declined entry stays'
