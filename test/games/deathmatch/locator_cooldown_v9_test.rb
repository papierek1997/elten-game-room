require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../support/localization'
require_relative '../../../lib/deathmatch/engine'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'
GameRoomTestLocalization.use_language('en')

clock = Struct.new(:now).new(100.0)
$native_tutorial_driver = DeathmatchClientTest::KeyboardDriver.new(Struct.new(:now).new(0.0))
EltenAPI::KeyboardState.reset
$native_tutorial_driver.snapshot([], [])
engine = GameRoomDeathmatch::Engine.new(player_count: 3)
engine.players.each_with_index do |player, seat|
  player.x, player.y, player.angle = 4.0 + seat * 4, 4.0, 90.0
end
build = lambda do |viewer = 0, teams = nil|
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob Carol],
    viewer: viewer, scores: [0, 0, 0], deaths: [0, 0, 0], teams: teams, finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  surface.fields.first.instance_variable_set(:@clock, -> { clock.now })
  texts, calls = [], []
  surface.define_singleton_method(:speak) { |text| texts << text }
  surface.on_deathmatch_command = ->(command, *args) { calls << [command, *args]; false }
  surface.present(engine.snapshot, '')
  [surface, texts, calls]
end
surface, texts, calls = build.call
press_v = lambda do
  texts.clear
  surface.handle_command('targets')
end
press_v.call
assert(texts == ['Bob: 4 metres.'] && calls == [['locate', 1]], 'First V command did not read and locate the nearest opponent')
clock.now = 114.9
press_v.call
assert(texts == ['Locator available in 1 second.'], "V at 14.9 s leaked target info or failed to ceil/pluralize: #{texts.inspect}")
assert(calls == [['locate', 1]], 'V during cooldown called the locator sound callback')
clock.now = 115.0
press_v.call
assert(texts == ['Bob: 4 metres.'] && calls == [['locate', 1], ['locate', 1]], 'V at exactly 15.0 s did not become available')
puts 'PASS V command: first readout, rounded-up singular refusal at 14.9 s without locate sound, exact 15.0 s expiry'

texts.clear
surface.handle_command('opponent')
assert(texts == ['Locator available in 15 seconds.'] && calls.length == 2, 'Legacy opponent command bypasses targets cooldown')
clock.now = 128.9
texts.clear
surface.handle_command('targets')
assert(texts == ['Locator available in 2 seconds.'] && calls.length == 2, 'Fractional remaining seconds were not rounded up with the plural form')
clock.now = 130.0
texts.clear
surface.handle_command('opponent')
assert(texts == ['Bob: 4 metres.'] && calls.length == 3, 'Cooldown refusals extended the original deadline')
puts 'PASS V aliases share a deadline; plural seconds round up and rejected presses do not extend it'

other, other_texts, other_calls = build.call(1)
other.handle_command('targets')
assert(other_texts == ['Alice: 4 metres.'] && other_calls == [['locate', 0]], 'Another local player inherited the first player cooldown')
player = engine.players[0]
player.health, player.respawn_left, player.deaths = 0, 0.05, 1
surface.present(engine.snapshot, '')
surface.clear_input
clock.now = 131.0
texts.clear
surface.handle_command('opponent')
assert(texts == ['Locator available in 14 seconds.'] && calls.length == 3, 'Death or input clear reset the locator deadline')
engine.step(0.05)
assert(player.health > 0, 'Cooldown test did not execute an actual respawn')
surface.present(engine.snapshot, '')
clock.now = 144.9
texts.clear
surface.handle_command('targets')
assert(texts == ['Locator available in 1 second.'] && calls.length == 3, 'Respawn reset the locator deadline')
clock.now = 145.0
texts.clear
surface.handle_command('targets')
assert(texts.one? && texts.first.include?('metres.') && calls.length == 4, 'Locator did not recover at its pre-death deadline')
puts 'PASS local-player isolation and actual Engine death/respawn preserve the locator deadline'

clock.now = 200.0
engine.players[1].health = engine.players[2].health = 0
empty, empty_texts, empty_calls = build.call
2.times { empty.handle_command('targets') }
assert(empty_texts == Array.new(2, 'No living opponents nearby.') && empty_calls.empty?, 'Failed readout armed a cooldown or emitted locate sound')
engine.players[1].health = 100
empty.present(engine.snapshot, '')
empty_texts.clear
empty.handle_command('targets')
assert(empty_texts.one? && empty_texts.first.include?('metres.') && empty_calls == [['locate', 1]], 'Successful readout after a failed readout was blocked')
empty_texts.clear
empty.handle_command('targets')
assert(empty_texts == ['Locator available in 15 seconds.'] && empty_calls.length == 1, 'A successful text readout did not arm when audio was unavailable')
friend, friend_texts, friend_calls = build.call(0, [0, 0, 1])
friend.handle_command('opponent')
assert(friend_texts == ['No living opponents nearby.'] && friend_calls.empty?, 'Friend-only readout was considered a successful enemy locate')
engine.players[2].health = 100
friend.present(engine.snapshot, '')
friend_texts.clear
friend.handle_command('targets')
assert(friend_texts.one? && friend_texts.first.start_with?('Carol: ') && friend_calls == [['locate', 2]], 'Friend-only failure armed cooldown before an enemy appeared')
puts 'PASS empty/dead/friend-only readouts do not arm; successful text readout arms even without locator audio'
