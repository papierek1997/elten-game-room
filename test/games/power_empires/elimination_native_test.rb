# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/remote_seat'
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
assert(w.visible?(0,enemy[2]),'Defeated free-for-all player cannot observe the remaining battle')
assert_equal(:visible,w.survey(0,enemy[2])[:visibility])
wire=r::Match.new(w,%w[A B C D])
view=JSON.parse(JSON.generate(wire.view('A',sector:enemy[2])))
assert_equal('visible',view['visibility'])
assert(!view['objects'].empty?,'Remote observation has no visible objects')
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

allied=make.call([0,0,1,2])
destroy.call(allied,0); allied.step
assert(!allied.instance_variable_get(:@observing)[0],'Living allies gained an omniscient scout')
destroy.call(allied,1); allied.step
assert(allied.instance_variable_get(:@observing)[0] && allied.instance_variable_get(:@observing)[1], 'Defeated team did not enter observation')

# A scripted/custom objective can still have reinforcements after an empty roster.
campaign=r::World.new(map:r::Terrain.new(3,1,types:[:plain]*3,passages:[[0,1],[1,2]]),
  starts:[0,2],deposits:{},objective:->(*) { nil })
destroy.call(campaign,0);campaign.step
assert(campaign.take_events(0).none? { |row| row[1]==:defeat },'Empty campaign army was declared eliminated before its objective')

{'pl'=>'Wszystkie twoje jednostki zostały pokonane. Przegrywasz tą partię. Nadal możesz obserwować zmagania pozostałych dowódców.',
 'cs'=>'Všechny tvé jednotky byly poraženy. Tuto partii prohráváš. Stále můžeš sledovat boje ostatních velitelů.',
 'es'=>'Todas tus unidades han sido derrotadas. Pierdes esta partida. Puedes seguir observando los combates de los demás comandantes.',
 'ru'=>'Все твои войска разбиты. Ты проигрываешь эту партию. Ты можешь продолжить наблюдать за сражениями остальных командиров.'}.each do |lang,text|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>lang})
  assert_equal(text,field.send(:alert_text,[1,:defeat,0,nil,1]))
  if lang=='pl'
    assert_equal('Upadek gospodarki. Od teraz masz do dyspozycji tylko wojsko.',field.send(:alert_text,[1,:army_only,0,nil,1]))
    assert_equal('Ostatnia linia obrony. Dysponujesz już tylko budowlami obronnymi.',field.send(:alert_text,[1,:defences_only,0,nil,1]))
    assert_equal('Brak możliwości walki i odbudowy. Przegrywasz tę partię.',field.send(:alert_text,[1,:defeat,0,:no_recovery,1]))
  end
end
puts 'Elimination: one immediate notice, persistent channels, continuing battle, remote view, allied fog, campaign reinforcements and translations passed.'
