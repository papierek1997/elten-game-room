require_relative '../../support/binary_rules_load'
require_relative '../../support/deathmatch_rules'

failures = []
game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: DeathmatchRulesTest::Transport.new)
%w[en pl ru].each do |language|
  GameRoomTestLocalization.use_language(language)
  if language == 'pl'
    rules = game.rule_sections.flat_map(&:paragraphs).join("\n")
    ['Losowane jest jedno z dziesięciu ponumerowanych oryginalnych nagrań',
      'Uderzenie Twojego własnego strzału też słychać w miejscu trafienia.'].each do |expected|
      failures << "Polish rules omit #{expected}" unless rules.include?(expected)
    end
    ['Wybierane są wszystkie dziesięć', 'Także własne uderzenie słychać w jego miejscu.'].each do |obsolete|
      failures << "Polish rules retain #{obsolete}" if rules.include?(obsolete)
    end
  end
  scenarios = [
    ['lms', 'dm_kill', '1:0:1',
      'Alice defeated Bob. Lives left: 2.',
      'Alice pokonuje gracza Bob. Pozostałe życia: 2.'],
    ['deathmatch', 'dm_bot', '0:1:Bob',
      'Bob left. A computer took their place.',
      'Bob opuszcza mecz. Miejsce przejmuje komputer.']
  ]
  scenarios.each do |mode, action, value, english, polish|
    session = DeathmatchRulesTest.session(options: {'mode' => mode})
    event = DeathmatchRulesTest.event(action, value)
    replay = game.replay(session, [event], repository)
    raise "Rejected #{mode}/#{action} wording fixture" unless replay.accepted_events == [event]
    message = replay.history.find { |entry| entry.event_id == 1 && entry.kind == :move }&.text
    expected = language == 'pl' ? polish : english
    failures << "#{language}/#{action}: expected #{expected.inspect}, got #{message.inspect}" unless message == expected
    raise "Invalid #{language}/#{action} encoding" unless message&.encoding == Encoding::UTF_8 && message.valid_encoding?
  end
end
%w[games/deathmatch_support/rounds.rb games/deathmatch_support/seats.rb games/generated/rulebooks/deathmatch.rb].each do |path|
  raise "Source fallback: #{path}" unless BinaryRulesLoad.instance_variable_get(:@loaded)[File.join(BinaryRulesLoad::ROOT, path)]
end
raise failures.join("\n") unless failures.empty?
puts 'PASS binary EN/PL/RU fallback: exact reviewed ricochet wording and accepted LMS/departure history'
