# encoding: UTF-8
require_relative '../../support/host_source'
require_relative '../../support/game_room_language_runtime'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
GameRoomLanguageRuntime.load_host(EltenTestHost.root)
catalogs=%w[pl cs es ru].to_h { |code| [code,File.binread(File.join(GameRoomLanguageRuntime::ROOT,"locale/#{code.upcase}.mo"))] }
expected={
  'en'=>['1 archer','3 archers','5 archers','Disembark at the vehicle','Deliver and return B2','B2 secured. Total neutralized: 2 archers, 1 mage.'],
  'pl'=>['1 łucznik','3 łuczników','5 łuczników','Desant w miejscu pojazdu','Dostarcz do B2 i wróć','B2 zdobyte. Łącznie zneutralizowano: 2 łuczników, 1 mag.'],
  'cs'=>['1 lučištník','3 lučištníci','5 lučištníků','Vysadit u vozidla','Dopravit a vrátit se B2','B2 dobyto. Celkem zneškodněno: 2 lučištníci, 1 mág.'],
  'es'=>['1 arquero','3 arqueros','5 arqueros','Desembarcar donde está el vehículo','Transportar y regresar de B2','B2 conquistado. Total de objetivos neutralizados: 2 arqueros, 1 mago.'],
  'ru'=>['1 лучник','3 лучника','5 лучников','Высадить у транспорта','Доставить в B2 и вернуться','B2 захвачен. Всего нейтрализовано: 2 лучника, 1 маг.']}
crew_labels={'en'=>'Firing-position crew','pl'=>'Obsada stanowisk','cs'=>'Obsazení střeleckých pozic',
  'es'=>'Ocupantes de los puestos de tiro','ru'=>'Расстановка стрелков'}
sector_words={
  'en'=>['B2 defended. Total neutralized: 2 archers, 1 mage.','B2 under repeated attack.'],
  'pl'=>['B2 obronione. Łącznie zneutralizowano: 2 łuczników, 1 mag.','B2 nękane ciągłymi atakami.'],
  'cs'=>['B2 ubráněno. Celkem zneškodněno: 2 lučištníci, 1 mág.','B2 pod opakovanými útoky.'],
  'es'=>['B2 defendido. Total de objetivos neutralizados: 2 arqueros, 1 mago.','B2 sufre ataques repetidos.'],
  'ru'=>['B2 отбит. Всего нейтрализовано: 2 лучника, 1 маг.','B2 подвергается повторным атакам.']}
progress_words={
  'en'=>'Fighting at B2. Neutralized: 11 archers, 1 mage.',
  'pl'=>'Trwają walki na polu B2. Pokonano: 11 łuczników, 1 mag.',
  'cs'=>'Boje na B2 pokračují. Zneškodněno: 11 lučištníků, 1 mág.',
  'es'=>'Continúan los combates en B2. Objetivos neutralizados: 11 arqueros, 1 mago.',
  'ru'=>'Бои на B2 продолжаются. Нейтрализовано: 11 лучников, 1 маг.'}
GameRoomLanguageRuntime.protect_host do
  expected.each do |language,words|
    runtime=GameRoomLanguageRuntime::Runtime.new(settings:{'interface_language'=>language},catalogs:catalogs).start
    Programs.with_runtime(runtime) { runtime.require_file('lib/power_empires/playfield.rb') }
    field=runtime.namespace::GameRoomPowerEmpires::Playfield.allocate
    [1,3,5].each_with_index { |n,i| assert_equal(words[i],field.send(:unit_count,:archer,n),language) }
    grid=Object.new
    def grid.coordinate_label(x,y); "#{(65+x).chr}#{y+1}"; end
    field.instance_variable_set(:@grid,grid)
    field.instance_variable_set(:@seat,Struct.new(:width).new(10))
    assert_equal(words[3],field.send(:action_label,[:unload_here,nil,[1]]))
    assert_equal(crew_labels.fetch(language),field.send(:action_label,[:deck_crew,nil,[1]]))
    building_names={'en'=>'Building','pl'=>'Budowanie','cs'=>'Stavění','es'=>'Construcción','ru'=>'Строительство'}
    assert_equal(building_names.fetch(language),field.send(:action_label,[:building_menu,nil,[1]]))
    search_names={'en'=>'Search for the enemy','pl'=>'Szukaj przeciwnika','cs'=>'Hledej nepřítele','es'=>'Buscar al enemigo','ru'=>'Искать противника'}
    assert_equal(search_names.fetch(language),field.send(:action_label,[:search,nil,[1]]))
    attempt_words={'en'=>'Conversion attempt:','pl'=>'Próba przejęcia:','cs'=>'Pokus o převzetí:','es'=>'Intento de conversión:','ru'=>'Попытка обращения:'}
    attempt=field.send(:alert_text,[0,:conversion_attempt,11,['mage',2,14],1])
    assert(attempt.start_with?(attempt_words.fetch(language)) && attempt.include?('2, B2.'),attempt)
    blocked_words={'en'=>'Search stopped:','pl'=>'Poszukiwanie zatrzymane:','cs'=>'Hledání zastaveno:','es'=>'Búsqueda detenida:','ru'=>'Поиск остановлен:'}
    blocked=field.send(:alert_text,[0,:search_blocked,11,nil,1])
    assert(blocked.start_with?(blocked_words.fetch(language)) && blocked.include?('B2'),blocked)
    behavior={'en'=>'Behavior','pl'=>'Zachowanie','cs'=>'Chování','es'=>'Comportamiento','ru'=>'Поведение'}
    assert_equal(behavior.fetch(language),field.send(:action_label,[:behavior_menu,nil,[1]]))
    # Building casualties must format through the same five binary catalogs
    # without entering the troop-only plural formatter.
    mixed=field.send(:alert_text,[0,:losses,11,{archer:3,mill:1},1])
    assert(mixed.include?(words[1]) && mixed.include?(field.send(:label,:mill)),language)
    partial={'en'=>'Order partially carried out.','pl'=>'Rozkaz wykonany częściowo.',
      'cs'=>'Rozkaz byl splněn částečně.','es'=>'Orden cumplida parcialmente.','ru'=>'Приказ выполнен частично.'}
    assert(field.send(:alert_text,[0,:posts_full,0,['gate',1,true],1]).start_with?(partial.fetch(language)),language)
    assert_equal(words[4],field.send(:action_label,[:deliver,11,[1]]))
    assert_equal(progress_words.fetch(language),field.send(:alert_text,[0,:sector_progress,11,[[:archer,11],[:mage,1]],1]))
    progress=field.send(:alert_text,[0,:sector_progress,11,[[:archer,3],[:mill,1]],1])
    assert(progress.include?(words[1]) && progress.include?(field.send(:label,:mill)),language)
    secured=field.send(:secured_sector_text,'B2',[[:archer,2],[:mage,1]])
    assert_equal(words[5],secured)
    assert_equal(sector_words.fetch(language)[0],field.send(:secured_sector_text,'B2',[[:archer,2],[:mage,1]],defended:true))
    assert_equal(sector_words.fetch(language)[1],field.send(:alert_text,[0,:sector_harassed,11,nil,1]))
    assert(secured.encoding==Encoding::UTF_8 && secured.valid_encoding?,'Binary loading damaged speech encoding')
  end
end
puts 'Feedback translations: binary-loaded five languages, count forms, approved desant names and secured-sector sentence passed.'
