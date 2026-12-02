# encoding: UTF-8
require_relative '../../support/host_source'
require_relative '../../support/game_room_language_runtime'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
GameRoomLanguageRuntime.load_host(EltenTestHost.root)
catalogs=%w[pl cs es ru].to_h { |code| [code,File.binread(File.join(GameRoomLanguageRuntime::ROOT,"locale/#{code.upcase}.mo"))] }
expected={
  'en'=>['1 archer','3 archers','5 archers','Disembark at the vehicle','Deliver and return B2','B2 secured. Neutralized: 2 buildings and 1 unit.'],
  'pl'=>['1 łucznik','3 łuczników','5 łuczników','Desant w miejscu pojazdu','Dostarcz i wróć B2','B2 zdobyte. Zneutralizowano 2 budynki i 1 jednostkę.'],
  'cs'=>['1 lučištník','3 lučištníci','5 lučištníků','Vysadit u vozidla','Dopravit a vrátit se B2','B2 dobyto. Zneškodněné cíle: 2 budovy a 1 jednotka.'],
  'es'=>['1 arquero','3 arqueros','5 arqueros','Desembarcar donde está el vehículo','Transportar y regresar de B2','B2 conquistado. Objetivos neutralizados: 2 edificios y 1 unidad.'],
  'ru'=>['1 лучник','3 лучника','5 лучников','Высадить у транспорта','Доставить в B2 и вернуться','B2 захвачен. Нейтрализовано: 2 здания и 1 единица.']}
crew_labels={'en'=>'Firing-position crew','pl'=>'Obsada stanowisk','cs'=>'Obsazení střeleckých pozic',
  'es'=>'Ocupantes de los puestos de tiro','ru'=>'Расстановка стрелков'}
sector_words={
  'en'=>['B2 defended. Neutralized: 2 buildings and 1 unit.','B2 under repeated attack.'],
  'pl'=>['B2 obronione. Zneutralizowano 2 budynki i 1 jednostkę.','B2 nękane ciągłymi atakami.'],
  'cs'=>['B2 ubráněno. Zneškodněné cíle: 2 budovy a 1 jednotka.','B2 pod opakovanými útoky.'],
  'es'=>['B2 defendido. Objetivos neutralizados: 2 edificios y 1 unidad.','B2 sufre ataques repetidos.'],
  'ru'=>['B2 отбит. Нейтрализовано: 2 здания и 1 единица.','B2 подвергается повторным атакам.']}
GameRoomLanguageRuntime.protect_host do
  expected.each do |language,words|
    runtime=GameRoomLanguageRuntime::Runtime.new(settings:{'interface_language'=>language},catalogs:catalogs).start
    Programs.with_runtime(runtime) { runtime.require_file('lib/sound_rts/playfield.rb') }
    field=runtime.namespace::GameRoomRTS::Playfield.allocate
    [1,3,5].each_with_index { |n,i| assert_equal(words[i],field.send(:unit_count,:archer,n),language) }
    grid=Object.new
    def grid.coordinate_label(x,y); "#{(65+x).chr}#{y+1}"; end
    field.instance_variable_set(:@grid,grid)
    field.instance_variable_set(:@seat,Struct.new(:width).new(10))
    assert_equal(words[3],field.send(:action_label,[:unload_here,nil,[1]]))
    assert_equal(crew_labels.fetch(language),field.send(:action_label,[:deck_crew,nil,[1]]))
    assert_equal(words[4],field.send(:action_label,[:deliver,11,[1]]))
    secured=field.send(:secured_sector_text,'B2',[2,1])
    assert_equal(words[5],secured)
    assert_equal(sector_words.fetch(language)[0],field.send(:secured_sector_text,'B2',[2,1],defended:true))
    assert_equal(sector_words.fetch(language)[1],field.send(:alert_text,[0,:sector_harassed,11,nil,1]))
    assert(secured.encoding==Encoding::UTF_8 && secured.valid_encoding?,'Binary loading damaged speech encoding')
  end
end
puts 'Feedback translations: binary-loaded five languages, count forms, approved desant names and secured-sector sentence passed.'
