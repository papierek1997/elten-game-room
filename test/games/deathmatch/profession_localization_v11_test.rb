require_relative '../../support/binary_rules_load'
require_relative '../../support/deathmatch_rules'
require_relative '../../../lib/deathmatch/engine'

failures = []
game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: DeathmatchRulesTest::Transport.new)
%w[en pl ru].each do |language|
  GameRoomTestLocalization.use_language(language)
  sections = game.rule_sections
  rules = sections.flat_map { |section| [section.title, *section.paragraphs] }.join("\n")
  expected, obsolete = if language == 'pl'
    [['Profesje', 'Żołnierz, Berserker, Partyzant lub Najemnik', 'Szarża Berserkera', 'Partyzant: 100 punktów zdrowia, prędkość 7,1',
      'Strzała nie trafia natychmiast', 'przeładowanie trwające 4,3 sekundy', 'Najemnik: 125 punktów zdrowia',
      '30 jednostek mapy u Żołnierza i Berserkera, 40 u Najemnika i 21 u Partyzanta', 'Dawna Uncle-Susi nazywa się teraz Goliat',
      'Pięści i nóż sięgają na 5 jednostek mapy', 'Doom-90 zadaje 25 punktów obrażeń, ma 50 nabojów w magazynku, razem 450', 'M: szarża do przodu jako Berserker',
      '.: odskok w prawo jako Partyzant.', '8: wybierz MP-5 (Żołnierz, Berserker), Goliata (Najemnik) lub noże do rzucania (Partyzant).'],
      ['więc Uncle-Susi nie jest', 'Zaczynasz ze 100 punktami zdrowia.', 'Postać porusza się z prędkością sześciu metrów na sekundę.']]
  else
    [['Professions', 'Soldier, Berserker, Partisan or Mercenary', 'Berserker charge', 'Partisan: 100 health, speed 7.1',
      'An arrow is not instant', 'a 4.3-second reload', 'Mercenary: 125 health',
      '30 map units for a Soldier or Berserker, 40 for a Mercenary and 21 for a Partisan', 'The former Uncle-Susi is now called Goliat',
      'Fists and Knife reach 5 map units', 'Doom-90 deals 25 damage, holds 50 rounds per magazine, 450 in total', 'M: charge forward as a Berserker',
      '.: dodge right as a Partisan.', '8: select MP-5 (Soldier, Berserker), Goliat (Mercenary) or Throwing knives (Partisan).'],
      ['so Uncle-Susi is not', 'You begin with 100 health.', 'Movement speed is six metres per second. Moving']]
  end
  expected.each { |text| failures << "#{language} rules omit #{text}" unless rules.include?(text) }
  obsolete.each { |text| failures << "#{language} rules retain #{text}" if rules.include?(text) }
  failures << "#{language} rules are not valid UTF-8" unless rules.encoding == Encoding::UTF_8 && rules.valid_encoding?

  session = DeathmatchRulesTest.session(players: %w[Alice Bob], options: {'deathmatch_professions' => 1})
  event = DeathmatchRulesTest.event('dm_profession', JSON.generate([1, 0, 'Bob', 'partisan']))
  replay = game.replay(session, [event], repository)
  history = replay.history.find { |entry| entry.event_id == 1 && entry.kind == :move }&.text
  history_expected = language == 'pl' ? 'Bob wybiera profesję: Partyzant.' : 'Bob chose Partisan.'
  failures << "#{language} choice history: #{history.inspect}" unless history == history_expected

  pending = GameSurfaces::DeathmatchSurface.new(game.surface_spec(game.replay(session, [], repository), 'Alice'))
  list = pending.fields.first
  options_expected = if language == 'pl'
    ['Żołnierz. Wszechstronny wojownik z karabinami szturmowymi.', 'Berserker. Silniejszy przy niskim zdrowiu, leczy się za zabójstwa i szarżuje z bronią do walki wręcz.',
      'Partyzant. Szybki, cichy wojownik z zatrutym łukiem i odskokami w bok.', 'Najemnik. Więcej zdrowia i amunicji, wolniejszy ruch i ochrona podczas stania w miejscu.']
  else
    ['Soldier. Balanced fighter with assault rifles.', 'Berserker. Stronger at low health, heals on kills and charges with melee weapons.',
      'Partisan. Fast, quiet fighter with a poisonous bow and sideways dodges.', 'Mercenary. More health and ammunition, slower movement and protection when stationary.']
  end
  locked_options = options_expected.each_with_index.map do |description, index|
    level = [1, 25, 50, 75][index]
    suffix = language == 'pl' ? "Dostępna od poziomu #{level}." : "Available from level #{level}."
    index == 0 ? description : "#{description} #{suffix}"
  end
  failures << "#{language} locked choice list: #{list.options.inspect}" unless list.is_a?(ListBox) && list.options == locked_options
  list.progression_level = 75
  failures << "#{language} unlocked choice list: #{list.options.inspect}" unless list.options == options_expected
  header = language == 'pl' ? 'Wybierz profesję' : 'Choose a profession'
  failures << "#{language} choice header: #{list.header.inspect}" unless list.header == header

  surface = GameSurfaces::DeathmatchSurface.new(game.surface_spec(replay, 'Bob'))
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  engine.configure_professions([nil, 'partisan'])
  surface.present(engine.snapshot, '')
  said = []
  surface.define_singleton_method(:speak) { |message| said << message }
  %w[health scores].each { |command| surface.handle_command(command) }
  readouts = language == 'pl' ? ['100 z 100 zdrowia.', 'Alice, wybiera profesję: zabójstwa 0, śmierci 0. Bob, Partyzant: zabójstwa 0, śmierci 0.'] :
    ['100 health out of 100.', 'Alice, Choosing a profession: 0 kills, 0 deaths. Bob, Partisan: 0 kills, 0 deaths.']
  readouts = ['100 health out of 100.', 'Alice, Choosing a profession: 0 kills, 0 deaths. Bob, Partisan: 0 kills, 0 deaths.'] if language == 'ru'
  failures << "#{language} readouts: #{said.inspect}" unless said == readouts
  failures << "#{language} readout encoding" unless said.all? { |text| text.encoding == Encoding::UTF_8 && text.valid_encoding? }
end
%w[games/deathmatch.rb games/deathmatch_support/professions.rb games/generated/rulebooks/deathmatch.rb
  lib/game_surfaces/deathmatch_surface.rb lib/deathmatch/profession_surface.rb].each do |path|
  failures << "Source fallback: #{path}" unless BinaryRulesLoad.instance_variable_get(:@loaded)[File.join(BinaryRulesLoad::ROOT, path)]
end
raise failures.join("\n") unless failures.empty?
puts "PASS #{ARGV.first ? 'package' : 'binary source'} profession rules, choice list, history and readouts in EN/PL with RU fallback"
