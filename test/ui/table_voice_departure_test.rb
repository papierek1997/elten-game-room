require_relative '../support/table_voice_controller'
require_relative '../../lib/table_voice_membership'
device=LocalConferenceDevice.new
voice={'status'=>'ready','head'=>'voice-head','channel_id'=>555,'name'=>'Our table','creator'=>'Alice','password'=>''}
table={'__id'=>20,'voice'=>voice}
device.channel=Struct.new(:id,:name).new(555,'Our table')
membership=GameRoomTableVoiceMembership.new(conference:device)
membership.remember(table)
assert(membership.connected?(table.merge('voice'=>GameRoomTableVoice.empty)),'Cleared invitation lost the connected conference identity')
assert(membership.depart(table.merge('voice'=>GameRoomTableVoice.empty)),'Departure failed')
assert_equal(1,device.leaves,'Cleared published invitation lost the local channel')
device.channel=Struct.new(:id,:name).new(555,'Unrelated recycled channel')
assert(!membership.connected?(table),'An unrelated conference enabled the table-only departure choice')
assert(membership.depart(table),'Unrelated-channel departure failed')
assert_equal(1,device.leaves,'Departure disconnected an unrelated conference')
device.channel=Struct.new(:id,:name).new(555,'Our table')
device.leave_success=false
membership.remember(table)
assert_equal(false,membership.depart(table),'Failed native leave reported success')
device.leave_success=true
assert(membership.depart(table.merge('voice'=>GameRoomTableVoice.empty)),'Failed leave discarded retry identity')
assert_equal(3,device.leaves)

room=NativeRoomHarness.new(users:%w[Alice Bob])
host,guest=room.transports.values_at('Alice','Bob')
claim=room.as('Alice'){host.change_table_voice(room.table,{'operation'=>'claim','previous'=>''},actor:'Alice')}
room.as('Alice'){host.change_table_voice(room.table,{'operation'=>'publish','previous'=>claim[:voice]['head'],'channel_id'=>555,'name'=>'Our table','password'=>''},actor:'Alice')}
room.as('Alice'){host.append_activity(table:room.table,kind:'left',actor:'Alice')}
current=room.as('Bob'){guest.table_voice(room.table,force:true)}
assert_equal('none',current['status'],'Creator departure retained a joinable invitation')
new_claim=room.as('Bob'){guest.change_table_voice(room.table,{'operation'=>'claim','previous'=>current['head']},actor:'Bob')}
assert_equal(true,new_claim[:accepted],'Departure head was not shared by validator and projection')
puts 'PASS confirmed table departure: retained native identity, failed leave retry, unrelated channel isolation and authenticated creator invitation withdrawal'

delayed=LocalConferenceDevice.new
delayed.channel=Struct.new(:id).new(0)
pending=GameRoomTableVoiceMembership.new(conference:delayed)
pending.remember(table)
other=voice.merge('head'=>'later','name'=>'Replacement conversation','channel_id'=>556,'creator'=>'Carol')
published=table.merge('voice'=>other)
pending.observe(published) # Another invitation is not a successful join.
delayed.channel=Struct.new(:id,:name).new(555,'Our table')
assert_equal(voice,pending.context(published)['voice'],'New invitation hid a delayed native join')
assert_equal(other,pending.context(published.merge('__id'=>21))['voice'],'Connection identity leaked to another table')
assert(pending.depart(published),'Asynchronous join lost its table identity')
assert_equal(1,delayed.leaves,'The native update arrived after remember and was not disconnected')

kept=LocalConferenceDevice.new
kept.channel=Struct.new(:id,:name).new(555,'Our table')
retained=GameRoomTableVoiceMembership.new(conference:kept)
retained.remember(table)
assert(retained.depart(table,disconnect:false),'Table-only departure failed')
assert_equal(0,kept.leaves,'Table-only departure called Conference.leave')
assert_equal(555,kept.channel.id,'Table-only departure changed the conference')
assert(!retained.connected?(table.merge('voice'=>GameRoomTableVoice.empty)),'Table-only departure retained an obsolete table tracker')

# Join acknowledged, then the table leaves before the local channel arrives.
# Only a confirmed ordinary leave may disconnect that exact connection.
[:leave, :table_only, :wrong_name, :new_join, :expired, :account_changed].each do |mode|
  local=LocalConferenceDevice.new
  local.channel=Struct.new(:id,:name).new(0,'')
  now,account=10.0,'Alice'
  tracker=GameRoomTableVoiceMembership.new(conference:local,clock:->{now},user:->{account})
  tracker.remember(table)
  assert(tracker.connected_or_joining?(published),'Replaced invitation hid pending join from departure choices')
  assert(tracker.depart(published,disconnect:mode!=:table_only),'Table departure failed before channel delivery')
  assert(!tracker.departure_due?,'A lookup was treated as a current voice connection')
  tracker.remember(published) if mode==:new_join
  now+=120 if mode==:expired
  account='Carol' if mode==:account_changed
  local.channel=Struct.new(:id,:name).new(555,mode==:wrong_name ? 'Other' : 'Our table')
  2.times { tracker.finish_departure if tracker.departure_due? }
  assert_equal(mode==:leave ? 1 : 0,local.leaves,"#{mode}: deferred leave reached the wrong conference or ran twice")
  assert_equal(mode==:expired,!!tracker.take_departure_warning,"#{mode}: uncertain cleanup was silent or an unrelated user was notified")
end
