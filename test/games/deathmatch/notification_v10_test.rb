require_relative '../../support/widget'
require_relative '../../support/localization'
require_relative '../../../games/deathmatch'
require_relative '../../../lib/table_variant'

GameRoomTestLocalization.use_language('en')
game = GameRoomGames::Deathmatch.new
%w[deathmatch team lms].zip(%w[frag_limit team_frag_limit round_limit], ['Deathmatch', 'Team deathmatch', 'Last Man Standing']).each do |mode, key, label|
  options = game.default_options.merge('mode' => mode, 'frag_limit' => 50, 'team_frag_limit' => 5, 'round_limit' => 20,
    '__secret' => 'secret', 'full_p2p' => true, 'deathmatch_hrtf' => false)
  payload = GameRoomTableVariant.payload(game, options)
  assert(payload['options'].keys == ['mode', 'map', key], "Wrong notification keys for #{mode}: #{payload}")
  expected = [label, game.notification_choice(options, 'map'), options[key].to_s].join(', ')
  assert(GameRoomTableVariant.text(game, payload) == expected, "Wrong notification for #{mode}")
  worker, said = WidgetManualWorker.new, []
  row = WidgetSnapshot.new(table: {'__id' => 5})
  reader = GameRoomTableOptionsReader.new(loader: ->(_) { {status: :ready, game: 'deathmatch', options: JSON.generate(options)} },
    selected: -> { row }, id_for: ->(s) { s.table['__id'] }, active: -> { true }, speaker: ->(s) { said << s },
    game_for: ->(_) { game }, worker: worker)
  assert(reader.request, 'Ctrl+R not scheduled')
  worker.finish
  reader.update
  assert(said == [game.table_options_announcement(options)], 'Ctrl+R diverges from table settings')
  inactive = (%w[frag_limit team_frag_limit round_limit] - [key]).map { |k| game.option_definitions.find { |d| d.key == k }.label }
  assert(inactive.none? { |text| said.first.include?("#{text}: ") }, 'Ctrl+R includes inactive limit')
  reader.close
end
[{}, {'frag_limit' => 10}, {'mode' => 'unknown', 'round_limit' => 5}, {'mode' => 'lms', 'round_limit' => 99}].each do |options|
  text = GameRoomTableVariant.text(game, GameRoomTableVariant.payload(game, options))
  assert(text == (options['mode'] == 'lms' ? 'Last Man Standing' : ''), "Missing/unknown options fabricated defaults: #{text}")
end
[nil, [], 'broken', {'format' => 2}, {'format' => 1, 'options' => []}].each do |payload|
  assert(GameRoomTableVariant.text(game, payload).empty?, 'Malformed payload rendered')
end
payload = GameRoomTableVariant.payload(game, {'mode' => 'deathmatch', 'frag_limit' => 0})
assert(GameRoomTableVariant.text(game, payload) == 'Deathmatch, No limit, anyone can join a match in progress', 'Unlimited notification missing')
GameRoomTestLocalization.use_language('pl')
assert(GameRoomTableVariant.text(game, payload) == 'Deathmatch, Bez limitu, każdy może dołączyć do już trwającej gry', 'Notification not rendered in recipient language')
puts 'PASS mode/map/active limit, unknown options, privacy, Ctrl+R and recipient-language notification'
