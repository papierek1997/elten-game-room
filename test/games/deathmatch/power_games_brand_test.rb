require_relative '../../support/binary_rules_load'

source = JSON.parse(File.read(File.join(BinaryRulesLoad::ROOT, 'tools/data/rulebooks/deathmatch.json'), encoding: 'UTF-8'))
game = GameRoomGames::Deathmatch.new
%w[en pl].each do |language|
  GameRoomTestLocalization.use_language(language)
  sections = game.rule_sections
  expected = source.fetch('sections').flat_map do |section|
    [section.fetch('title').fetch(language), *section.fetch('paragraphs').map { |pair| pair.fetch(language) }]
  end
  actual = sections.flat_map { |section| [section.title, *section.paragraphs] }
  raise "#{language}: binary rulebook differs from the authored rules" unless actual == expected
  text = actual.join("\n")
  raise "#{language}: Deathmatch retains the old application name" if text.include?('Game Room')
  raise "#{language}: Deathmatch omits the Power Games name" unless text.include?('Power Games')
  raise "#{language}: invalid binary rulebook encoding" unless actual.all? { |value| value.encoding == Encoding::UTF_8 && value.valid_encoding? }
  puts "PASS #{language}: binary Deathmatch rules use Power Games and match authored text"
end
raise 'Polish app name differs from upstream' unless GameRoomLocalization.translate('Power Games') == 'Power Games'
loaded = BinaryRulesLoad.instance_variable_get(:@loaded)
%w[games/deathmatch.rb games/generated/rulebooks/deathmatch.rb].each do |path|
  raise "Source fallback: #{path}" unless loaded[File.join(BinaryRulesLoad::ROOT, path)]
end
