ENV['ELTEN_TEST_NATIVE_UI'] = '1'
require_relative '../../support/binary_rules_load'

%w[en pl].each do |language|
  GameRoomTestLocalization.use_language(language)
  game = EltenGameRoom::GAME_REGISTRY.build('deathmatch')
  book = JSON.parse(File.read(File.expand_path('../../../tools/data/rulebooks/deathmatch.json', __dir__), encoding: 'UTF-8'))
  book.fetch('sections').zip(game.rule_sections).each do |authored, compiled|
    expected = authored.fetch('paragraphs').map { |pair| pair.fetch(language) }
    raise "Stale #{language} Deathmatch rules: #{authored.fetch('id')}" unless compiled.paragraphs == expected
    raise "Invalid #{language} rule encoding" unless compiled.paragraphs.all? { |text| text.encoding == Encoding::UTF_8 && text.valid_encoding? }
  end
  expected_levels = language == 'pl' ? ['Łatwy', 'Normalny', 'Trudny', 'Szalony', 'Niemożliwy'] : %w[Easy Normal Hard Insane Impossible]
  expected_levels << (language == 'pl' ? 'Treningowy (unika, nie atakuje)' : 'Training (dodges without attacking)')
  raise "Untranslated #{language} bot levels" unless game.computer_level_choices.map(&:label) == expected_levels
  announcement = game.computer_added_announcement('bot:1:1', 'medium')
  raise "Missing #{language} level announcement" unless announcement.include?(expected_levels[3])
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  tips = surface.fields.first.instance_variable_get(:@customtips)
  %w[J L].each do |key|
    direction = key == 'J' ? 'left' : 'right'
    source = "#{key}: turn #{direction}."
    expected = language == 'pl' ? RULES_CATALOG.fetch(source) : source
    raise "Missing #{language} configurable-turn field help" unless tips.include?(expected)
  end
  raise "Stale #{language} three-degree help" if tips.any? { |text| text.match?(/3 degrees|3 stopnie/) }
  raise "Invalid #{language} field help encoding" unless tips.all? { |text| text.encoding == Encoding::UTF_8 && text.valid_encoding? }
end
puts 'PASS v13 binary EN/PL rules, native surface help, bot levels and UTF-8; package loading has no production disk fallback'
