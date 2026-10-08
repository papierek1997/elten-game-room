require_relative '../../support/binary_rules_load'

failures = []
game = GameRoomGames::Deathmatch.new
%w[en pl cs es ru].each do |language|
  GameRoomTestLocalization.use_language(language)
  sections = game.rule_sections
  rules = sections.flat_map { |section| [section.title, *section.paragraphs] }.join("\n")
  expected, obsolete = if language == 'pl'
    [['41 map: 39 oryginalnych map RTR, Clocktower wider oraz Arena (legacy)', 'zalecaną liczbę graczy',
      'Clocktower od 2 do 6 osób', 'sizemap i squaremap', 'Wcześniej rozpoczęte mecze', 'Porównaj echolokację kroków'],
      ['41 niepustych oryginalnych map RTR']]
  else
    [['41 maps: 39 original RTR maps, Clocktower wider and Arena (legacy)', 'recommended player count',
      'Clocktower recommends 2 to 6 players', 'sizemap and squaremap', 'Previously started matches', 'Compare footstep echolocation'],
      ['41 nonempty original RTR maps']]
  end
  expected.each { |text| failures << "#{language} rules omit #{text}" unless rules.include?(text) }
  obsolete.each { |text| failures << "#{language} rules retain #{text}" if rules.include?(text) }
  failures << "#{language} rules are not valid UTF-8" unless rules.encoding == Encoding::UTF_8 && rules.valid_encoding?
end
%w[games/deathmatch.rb games/generated/rulebooks/deathmatch.rb].each do |path|
  failures << "Source fallback: #{path}" unless BinaryRulesLoad.instance_variable_get(:@loaded)[File.join(BinaryRulesLoad::ROOT, path)]
end
raise failures.join("\n") unless failures.empty?
puts "PASS #{ARGV.first ? 'package' : 'binary source'} v12 map rules in EN/PL and CS/ES/RU fallback"
