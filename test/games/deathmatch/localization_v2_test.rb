ENV['ELTEN_TEST_NATIVE_UI'] = '1'
require_relative '../../support/binary_rules_load'
require_relative '../../support/background_help_native'

spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
surface = GameSurfaces::DeathmatchSurface.new(spec)
tips = surface.fields.first.instance_variable_get(:@customtips)
expected = ['1: wybierz MK-14.', '2: wybierz M-60.', '3: wybierz SOSS-90.', '4: wybierz MG-4.',
  '5: wybierz pięści.', '6: wybierz Doom-90.', '7: wybierz strzelbę.', '8: wybierz MP-5.',
  '9: wybierz AK-47.', '0: wybierz nóż.', '-: wybierz M16.', '=: wybierz MJ420.',
  'Każdy widoczny przeciwnik ma osobny przestrzenny ping radaru: przed Tobą w odległości do 40 jednostek, a za Tobą przytłumiony ping w odległości do 10 jednostek.']
missing = expected - tips
raise "Missing Polish v2 arena help: #{missing.inspect}" unless missing.empty?
game = EltenGameRoom::GAME_REGISTRY.build('deathmatch')
book = game.rule_book(options: game.default_options)
text = book.documents.map(&:text).join(' ')
['185 stopni na sekundę', 'do 90 stopni', 'do 40 jednostek', 'do 10 jednostek', '0,304 sekundy', 'niezależne od kolejności znalezienia'].each do |fragment|
  raise "Missing Polish v2 rule: #{fragment}" unless text.include?(fragment)
end
raise 'Old exact-line radar claim remains in the installer' if text.include?('Sygnał potwierdza wycelowanie')
puts 'PASS binary Polish v2 help: twelve fixed weapon keys, directional radar, turn speed and updated rulebook'
