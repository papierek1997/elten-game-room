# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../../lib/power_empires/hosted_match'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
spoken='No way to fight or rebuild. You lose this match.'
make=->(teams=nil) { r::World.new(**r::Scenarios.skirmish('m1',4,seed:903045156),teams:teams) }
destroy=->(w,seat) { w.instance_variable_get(:@owned)[seat].values.dup.each { |u| w.send(:kill,u) } }
w=make.call
seat=r::Seat.new(w,0)
said=[]
field=r::Playfield.new(seat,announce:->(s){said<<s},objective:->{''},choose:->(*){},confirm:->(*){true},skirmish:true)
enemy=w.roster(3).first
assert(!w.visible?(0,enemy[2]),'Fixture enemy should start outside the player view')
field.receive_notices([[0,:attack,14,:ranged,1]],tick:0)
field.instance_variable_get(:@alerts).user_input(0)
destroy.call(w,0)
w.step
notes=w.take_events(0)
assert(w.outcome.nil?,'Elimination ended the whole four-player battle')
assert_equal(1,notes.count { |row| row[1]==:defeat })
assert(field.economic_defeat?, 'Lost elimination cause')
assert(w.roster(0).empty?,'Eliminated player still owns units')
# The whole map's geography opens, but never the surviving armies: an
# eliminated friend must not relay their moves to another player by chat.
assert(!w.visible?(0,enemy[2]),'Defeated free-for-all player still sees the remaining battle')
assert_equal(:remembered,w.survey(0,enemy[2])[:visibility],'Defeated player lost the map geography')
assert_equal(w.map.types[enemy[2]],w.survey(0,enemy[2])[:terrain])
assert(w.map.width*w.map.height>1 && (0...w.map.width*w.map.height).all? { |s| w.survey(0,s)[:visibility]!=:unknown },'Part of the map stayed unexplored')
wire=r::Match.new(w,%w[A B C D])
view=JSON.parse(JSON.generate(wire.view('A',sector:enemy[2])))
assert_equal('remembered',view['visibility'])
assert_equal([],view['rows'],'Remote view revealed surviving units')
owner=(1..3).find { |i| w.roster(i).any? { |u| u[0]==enemy[0] } }
live=JSON.parse(JSON.generate(wire.view(%w[A B C D][owner],sector:enemy[2])))
assert(!live['rows'].empty?,'The owner should still see the army the eliminated player cannot')
assert_equal([],w.roster(0),'Observation transferred control of enemy troops')
assert_equal([1,'selection'],wire.receive('A',{'cmd'=>'move','ids'=>[enemy[0]],'target'=>14,'n'=>1}))
field.receive_notices(notes,tick:w.tick)
assert_equal(spoken,said.last,'Defeat was delayed behind attack speech or selection quiet time')
field.receive_notices([],tick:w.tick+12)
assert_equal(1,said.count(spoken),'Defeat was repeated or lost')
assert_equal(spoken,said.last,'Old loss speech interrupted defeat')
before=field.cursor_sector
%i[combat alerts all].each do |channel|
  field.instance_variable_get(:@alerts).select_channel(channel)
  field.dispatch(:older_alert)
  assert_equal(spoken,said.last)
  assert_equal(before,field.cursor_sector,'Defeat incorrectly moved the cursor to A1')
end
10.times { w.step }
assert(w.take_events(0).none? { |row| row[1]==:defeat },'Defeat repeated')
# The receiving client recognizes the authority's defeat event after JSON transport.
remote=r::RemoteSeat.new(Object.new)
wire_notes=JSON.parse(JSON.generate({'tick'=>1,'notes'=>notes.select { |row| row[1]==:defeat }}))
remote.send(:apply,:alerts,nil,wire_notes)
assert_equal(notes.select { |row| row[1]==:defeat },remote.take_notices)

host=r::HostedMatch.new(match_id:'allied',layout: :m1,seed:903045156,accounts:%w[A B C D],owner:'A',teams:[0,0,1,2])
allied=host.world
destroy.call(allied,0); allied.step
ally_seat=host.seat(0)
ally_seat.enable_participant_observation
ally_field=r::Playfield.new(ally_seat,announce:->(*){},objective:->{''},choose:->(*){},confirm:->(*){true},skirmish:true)
assert(!allied.instance_variable_get(:@charting)[0],'Living allies gained an omniscient scout')

# A scripted/custom objective can still have reinforcements after an empty roster.
campaign=r::World.new(map:r::Terrain.new(3,1,types:[:plain]*3,passages:[[0,1],[1,2]]),
  starts:[0,2],deposits:{},objective:->(*) { nil })
destroy.call(campaign,0);campaign.step
assert(campaign.take_events(0).none? { |row| row[1]==:defeat },'Empty campaign army was declared eliminated before its objective')

{'pl'=>'Wszystkie twoje jednostki zostały pokonane. Przegrywasz tę partię. Nadal możesz przeglądać mapę i śledzić sojusznika, który pozostał w grze.',
 'cs'=>'Všechny tvé jednotky byly poraženy. Tuto partii prohráváš. Stále můžeš procházet mapu a sledovat spojence, který zůstal ve hře.',
 'es'=>'Todas tus unidades han sido derrotadas. Pierdes esta partida. Todavía puedes explorar el mapa y observar a un aliado que siga en la partida.',
 'ru'=>'Все твои войска разбиты. Ты проигрываешь эту партию. Ты можешь изучать карту и следить за союзником, который ещё в игре.'}.each do |lang,text|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>lang})
  assert_equal(text,ally_field.send(:alert_text,[1,:defeat,0,nil,1]))
  solo_text={'pl'=>'Przegrywasz tę bitwę. Nadal możesz przeglądać mapę.',
             'cs'=>'Prohráváš tuto bitvu. Stále si můžeš prohlížet mapu.',
             'es'=>'Has perdido la batalla. Puedes seguir explorando el mapa.',
             'ru'=>'Ты проиграл битву. Ты всё ещё можешь изучать карту.'}
  assert_equal(solo_text.fetch(lang),field.send(:alert_text,[1,:defeat,0,nil,1]))
  if lang=='pl'
    assert_equal('Upadek gospodarki. Od teraz masz do dyspozycji tylko wojsko.',field.send(:alert_text,[1,:army_only,0,nil,1]))
    assert_equal('Ostatnia linia obrony. Dysponujesz już tylko budowlami obronnymi.',field.send(:alert_text,[1,:defences_only,0,nil,1]))
    assert_equal('Brak możliwości walki i odbudowy. Przegrywasz tę partię.',field.send(:alert_text,[1,:defeat,0,:no_recovery,1]))
  end
end
destroy.call(allied,1); allied.step
assert(allied.instance_variable_get(:@charting)[0] && allied.instance_variable_get(:@charting)[1], 'Defeated team did not enter observation')
assert_equal(field.defeat_text,ally_field.defeat_text,'The last ally is no longer available')
puts 'Elimination: one immediate notice, persistent channels, continuing battle, remote view, allied fog, campaign reinforcements and translations passed.'
