require_relative '../../support/deathmatch_session'
require_relative '../../support/deathmatch/custom_maps'
require_relative '../../../lib/game_screen'

entry = GameRoomDeathmatch::CustomMaps.build(CustomMapFixture.document.serialize)
key = GameRoomSessionContent::OPTION_KEY
options = {'map' => entry.id, key => entry.payload}
game = GameRoomGames::Deathmatch.new
created = []
client = Struct.new(:closed) do
  def start; true; end
  def close; self.closed = true; end
end
factory = -> { created << client.new(false); created.last }
game.define_singleton_method(:build_client) { |*| factory.call }
repository = Object.new
repository.define_singleton_method(:session_id) { |session| session['__id'] }
screen = GameScreen.allocate
screen.instance_variable_set(:@game, game)
screen.instance_variable_set(:@repository, repository)
screen.instance_variable_set(:@game_services, {})
alerts = []
screen.define_singleton_method(:alert) { |text| alerts << text }
start = ->(id, value) { screen.send(:start_game_client, session: {'__id' => id, 'options' => JSON.generate(value)}) }
assert(start.call(1, options), 'valid custom map cannot start')
assert(created.length == 1, 'valid custom map did not create a client')
invalid = 'This custom map is missing, damaged or has fewer than eight valid spawn positions. Choose another map or create a new table.'
oversized = 'This map is too complex for online play. Its compressed data must not exceed 3072 bytes.'
cases = [
  [options.reject { |name, _| name == key }, invalid],
  [options.merge(key => nil), invalid],
  [options.merge(key => ''), invalid],
  [options.merge(key => 42), invalid],
  [options.merge(key => '!'), invalid],
  [options.merge(key => Base64.strict_encode64('x' * (GameRoomDeathmatch::CustomMaps::MAX_COMPRESSED_BYTES + 1))), oversized],
  [options.merge('map' => 'custom:' + '0' * 32), invalid]
]
cases.each_with_index do |(bad, message), index|
  assert(game.validation_error(bad) == message, "wrong validation message for case #{index}")
  assert(game.client_start_error({'options' => JSON.generate(bad)}) == message, "wrong startup message for case #{index}")
  2.times { assert(!start.call(index + 2, bad), 'bad payload can start a client') }
  assert(created.length == 1, 'bad payload invoked the client factory')
  assert(alerts.length == index + 1, 'bad payload did not alert once per session')
  assert(alerts.last == message, "wrong admission alert for case #{index}")
end
assert(created.first.closed, 'bad rematch kept the previous client alive')
assert(start.call(10, options), 'valid rematch cannot recover after rejected content')
assert(created.length == 2, 'valid rematch did not create a fresh client')
assert(start.call(10, options) && created.length == 2, 'same session recreated its client')
assert(start.call(11, {'map' => 'rtr_arena'}), 'original map startup changed')
puts 'PASS GameScreen custom-map admission: missing, corrupt, oversized and wrong ID rejected before construction; one alert; fresh valid rematch'
