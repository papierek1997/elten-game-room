# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/client'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
host=r::HostedMatch.new(match_id:'defeat-ui',layout: :m1,seed:42,accounts:%w[A B C],owner:'A',teams:[0,0,1])
w=host.world;seat=host.seat(0);seat.enable_participant_observation
said=[]
field=r::Playfield.new(seat,announce:->(s){said<<s},choose:->(*){0},objective:->{''},confirm:->(*) {raise 'Observation asked for a command'},
  skirmish:true,participant_name:->(n){%w[A B C][n]})
view=field.instance_variable_get(:@view)
original=seat.roster.first
view.directory_select([original[0]])
w.instance_variable_get(:@owned)[0].values.dup.each { |u| w.send(:kill,u) };w.step
field.receive_notices(w.take_events(0),tick:w.tick)
assert(view.selection.empty?,'Old command selection survived elimination')
field.dispatch(:all_workers)
assert(said.last.start_with?('Observing B:'),said.last)
assert(!said.last.include?('You control'),'Observation announced control')
assert(view.selection.all? { |u| w.roster(1).any? { |row| row[0]==u[0] } },'Roster did not belong to ally')
before=w.summary(0)[:sequence]
ally_ship=w.send(:lent_unit,1,:gunship,w.roster(1).first[2])
field.dispatch(:global_vehicles)
assert_equal([ally_ship.id],view.selection.map(&:first))
assert(said.last.start_with?('Observing B:'),said.last)
%i[next_order move use_target resign queue_order store1 force_order].each { |key| field.dispatch(key) }
assert_equal(before,w.summary(0)[:sequence],'An observer issued a command')
field.dispatch(:health)
assert(said.last.include?('Health:'),said.last)
w.instance_variable_get(:@owned)[1].values.dup.each { |u| w.send(:kill,u) };w.step
field.dispatch(:all_workers)
assert(said.last.include?('Only an ally'),said.last)
assert(view.selection.empty?,'Dead ally selection survived')

# Native persistent summary: twenty idle UI frames do not dismiss it, the
# actual shared battle timer continues and returns to its former form.
class DefeatNativeDriver < BackgroundHelpNativeDriver
  attr_reader :dialog
  attr_accessor :exit_key
  def tick(form)
    if form.instance_variable_get(:@wait) && form.fields.first.is_a?(GameRoomPowerEmpires::ResultReadout) && !@dialog
      @dialog=form;self.root=form;self.keys=Array.new(20) { [] }+[[exit_key]]
    end
    super
  end
end
[13,27].each do |key|
  driver=$native_tutorial_driver=DefeatNativeDriver.new
  driver.exit_key=key
  parent=GameRoomUI::Form.new([EditBox.new('Chat',quiet:true)],quiet:true)
  steps=0
  progress=GameRoomRealtime::Progress.new(program:Object.new,clock:->{driver.frames*0.1},key:[:defeat,key]) { steps+=1 }
  progress.attach(parent)
  speech=[]
  result=r::DefeatDialog.show(program:nil,progress:progress,parent:parent,text:'Persistent defeat text',
    cause_first:key==13,announce:->(s){speech<<s})
  assert_equal([key==13 ? 'Persistent defeat text' : "Defeat\nPersistent defeat text"],speech)
  assert_equal(key==13 ? :watch : :table,result)
  assert(steps>=15,"Defeat dialog froze simulation: #{steps}")
  assert_equal(parent,progress.instance_variable_get(:@form))
  assert_equal('Persistent defeat text',driver.dialog.fields.first.text)
  assert_equal(3,driver.dialog.fields.size)
  progress.close
end

# Public fate history is reconstructed without consuming the combat buffer.
client=r::Client.allocate
client.instance_variable_set(:@battle,Struct.new(:field).new(field))
client.instance_variable_set(:@participants,%w[A B C])
client.instance_variable_set(:@fates,{})
client.instance_variable_set(:@local_history,[])
client.instance_variable_set(:@local_history_revision,0)
2.times { client.send(:remember_participant_fates) }
assert_equal(['A defeated.','B defeated.'],client.local_history_entries)
assert_equal(2,client.local_history_revision)
assert(client.instance_variable_get(:@economic_defeat),'No cause on persistent screen')
assert(client.instance_variable_get(:@defeat_pending),'Defeat did not schedule its persistent screen')
puts 'Participant feedback: ally-only read-only controls, persistent defeat buttons, live timer, focus owner and deduplicated fate history passed.'
