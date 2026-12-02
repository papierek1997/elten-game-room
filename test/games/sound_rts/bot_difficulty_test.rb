require_relative '../../support/table_lifecycle_controls_2'
require_relative '../../support/native_room_harness'
require_relative '../../../lib/sound_rts/client'
game=GameRoomGames::CATALOG.build('sound_rts')
h=NativeRoomHarness.new(game:game,users:%w[Alice Bob],options:game.default_options.merge('difficulty'=>'normal'))
owner=h.users.first
lobby=LobbyRepository.new(ProgramDouble.new(h.broker.endpoint(owner)),transport:h.transports.fetch(owner),server_tables:{})
bots=[]
%w[easy hard normal].each do |level|
  result=h.as(owner) do
    lobby.add_bot(h.table,snapshot:lobby.snapshot_for(h.table)) do |table,who,players|
      JSON.generate(game.with_bot_difficulty(game.options_from_json(table['game_options']),who,level,players:players))
    end
  end
  assert(result.updated?,'Adding a configured computer failed')
  bots<<result.snapshot.bots.last
end
view=h.transports.fetch('Bob').room_snapshot(h.table,force:true)
options=game.options_from_json(view[:table]['game_options'])
assert(bots.map { |b| game.bot_difficulty(options,b) }==%w[easy hard normal],'Remote participant did not receive individual levels')
assert(game.bot_difficulty({'difficulty'=>'hard'},'bot:12:9')=='hard','Historical difficulty was not preserved')
assert(game.bot_difficulty({'bot_difficulties'=>{'Alice'=>'hard','bot:12:1'=>'untrusted'}},'bot:12:1')=='easy','Malformed configuration was accepted')
removed=h.as(owner) { lobby.remove_bot(h.table,snapshot:lobby.snapshot_for(h.table,force:true),participant:bots.first) }
assert(removed.snapshot.bots==bots.drop(1),'Removing a computer renumbered the remaining identities')
after=game.options_from_json(removed.snapshot.table['game_options'])
assert(removed.snapshot.bots.map { |b| game.bot_difficulty(after,b) }==%w[hard normal],'Removing one bot shifted another difficulty')
players=['Alice',*removed.snapshot.bots]
replay=Struct.new(:state,:players).new({options:after,boot:'0123456789abcdef'},players)
client=GameRoomRTS::Client.new(Object.new,game)
client.instance_variable_set(:@match,'difficulty-test')
assert(client.send(:battle_config,replay)[:bots]=={1=>:hard,2=>:normal},'Battle/handover configuration lost individual difficulties')

$game_room_test_user='Alice'
room=removed.snapshot
active=false
available=-> { GameRoomParticipantMenu.management_actions(room:room,game:game,active:active,viewer:'Alice',owner:'Alice') }
rows=RoomPresentation.user_rows(room.participants,observers:[],owner:'Alice',players:room.participants,active:false)
layout=GameRoomLayout::Screen.new(view_spec:GameRoomLayout::ViewSpec.new,history_items:[],user_items:rows,users_header:'Users',phase: :waiting,own_table:true)
calls=[]
GameRoomParticipantMenu.bind(layout,available:available,game:game,room:->{room}) { |*args| calls<<args }
layout.users.index=room.participants.index(bots[1])
menu=LifecycleMenu.new
layout.users.context(menu,false)
item=menu.items.find { |r| r[1]=='D' }
assert(item && item.first=='Difficulty level','Selected computer is missing Ctrl+Shift+D')
assert(GameRoomContextHelp.field_tips(layout.users).any? { |tip| tip.include?('Ctrl+Shift+D') },'Native user help omitted the new shortcut')
item.last.call
assert(calls==[[:bot_difficulty,bots[1]]],'Shortcut changed the wrong participant')
active=true
item.last.call
assert(calls.size==1,'A retained menu changed difficulty during the battle')
assert(!GameRoomParticipantMenu.management_actions(room:room,game:game,active:false,viewer:'Bob',owner:'Alice').include?(:bot_difficulty),'Guest could edit bot difficulty')
assert(!GameRoomParticipantMenu.management_actions(room:room,game:GameRoomGames::Uno.new,active:false,viewer:'Alice',owner:'Alice').include?(:bot_difficulty),'SoundRTS option leaked to another game')
puts 'SoundRTS per-bot levels: authenticated room propagation, stable identities, historical fallback, battle config and scoped native menu passed.'

# Exercise the actual application mutation boundary, including cancellation
# and a table change while its difficulty chooser is open.
app=LifecycleApp.new(NativeLiveSessionsBroker.new)
table=app.transport.create_room(name:'Difficulty dialog',game:'sound_rts',owner:'Alice',game_options:JSON.generate(game.default_options),capacity:8)
original=GameRoomUI.method(:choose_index)
picked=2
opened=0
during=nil
GameRoomUI.define_singleton_method(:choose_index) do |title,labels,**options|
  opened+=1
  assert(title=='Difficulty level' && labels==%w[Easy Normal Hard],'Difficulty picker has wrong labels')
  during&.call
  picked
end
begin
  result=app.send(:change_room_computer,table,:add_bot,nil)
  assert(result.updated?,'Application did not add the configured bot')
  who=result.snapshot.bots.first
  assert(game.bot_difficulty(game.options_from_json(result.snapshot.table['game_options']),who)=='hard','Application ignored selected difficulty')
  picked=0
  assert(app.send(:change_room_computer,table,:bot_difficulty,who)==true,'Editing selected difficulty failed')
  after=app.lobby.snapshot_for(table,force:true)
  assert(game.bot_difficulty(game.options_from_json(after.table['game_options']),who)=='easy','Edited level was not persisted')
  picked=nil
  app.send(:change_room_computer,table,:add_bot,nil)
  assert(app.lobby.snapshot_for(table,force:true).bots==[who],'Cancelling still added a bot')
  picked=1
  during=-> { app.transport.update_room(table,{'game_options'=>JSON.generate(game.default_options.merge('speed'=>2))},actor:'Alice') }
  app.send(:change_room_computer,table,:bot_difficulty,who)
  assert(app.notices.last=='The table changed while you were editing. Open its settings again.','Stale difficulty dialog overwrote changed table options')
ensure
  GameRoomUI.define_singleton_method(:choose_index,original)
end
puts 'Application difficulty dialog: add, edit, cancel and stale-table guard passed.'
