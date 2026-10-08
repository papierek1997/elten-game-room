require_relative '../../support/binary_rules_load'
require_relative '../../support/manual_form_timer'
require_relative '../../../lib/deathmatch/client'
require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/bot'
require_relative '../../../lib/deathmatch/audio'

paths = %w[games/deathmatch.rb lib/deathmatch/client.rb lib/deathmatch/engine.rb lib/deathmatch/bot.rb lib/deathmatch/audio.rb lib/deathmatch/mouse_input.rb lib/deathmatch/windows_mouse.rb lib/game_surfaces/deathmatch_surface.rb]
paths.each do |path|
  full = File.join(BinaryRulesLoad::ROOT, path)
  raise "Deathmatch runtime bypassed binary loading: #{path}" unless BinaryRulesLoad.instance_variable_get(:@loaded)[full]
end
registry = EltenGameRoom::GAME_REGISTRY
raise 'Deathmatch missing from binary registry' unless registry.ids.include?('deathmatch')
%w[Join\ game Deathmatch\ arena Frags\ to\ win].each do |source|
  raise "Missing Polish translation: #{source}" if RULES_CATALOG[source].to_s.empty?
end
game = registry.build('deathmatch')
book = JSON.parse(File.read(File.join(BinaryRulesLoad::ROOT, 'tools/data/rulebooks/deathmatch.json'), encoding: 'UTF-8'))
book.fetch('sections').each do |section|
  ([section.fetch('title')] + section.fetch('paragraphs')).each do |pair|
    expected = RULES_CATALOG.fetch(pair.fetch('en'))
    raise 'Untranslated Deathmatch rule paragraph' if expected.empty?
    actual = game.rule_book.documents.map(&:text).join("\n")
    next if section['id'] == 'controls' && pair.equal?(section['title'])
    raise "Polish binary rule missing: #{expected}" unless actual.include?(expected)
  end
end
session = {'__players' => %w[Alice Bob], '__insertion_user' => 'Alice', 'options' => JSON.generate(game.default_options)}
repo = Object.new
repo.define_singleton_method(:players_for) { |s| s.fetch('__players') }
repo.define_singleton_method(:actor_of) { |e, _| e['actor'] }
repo.define_singleton_method(:event_id) { |e| e['__id'] }
replay = game.replay(session, [], repo)
surface = GameSurfaces.build(game.surface_spec(replay, 'Charlie'))
raise 'Binary late visitor has no Polish join button' unless surface.fields.last.label == 'Dołącz do gry'.force_encoding('UTF-8')
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
bots = [GameRoomDeathmatch::Bot.new(0), GameRoomDeathmatch::Bot.new(1)]
4000.times do
  engine.step(0.05, inputs: bots.each_with_index.to_h { |bot, seat| [seat, bot.input(engine, 0.05)] })
  break if engine.players.any? { |player| player.kills >= 5 }
end
raise 'Binary engine cannot finish a real bot match' unless engine.players.any? { |player| player.kills >= 5 }
puts "PASS Deathmatch #{ARGV.first ? 'installer records' : 'binary source strings'}: complete Polish rules, late-join button and full bot match"
