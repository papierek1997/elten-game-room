require_relative '../../support/ui'
class Program
  def self.server_app(**_options); end
end
require_relative '../../../__app'

def assert(value, message); raise message unless value; end
registry = EltenGameRoom::GAME_REGISTRY
assert(registry.ids.include?('deathmatch'), 'Deathmatch is missing from the table game selector')
game = registry.build('deathmatch')
assert(game.effective_option_definitions.first.key == 'mode', 'Creating a table does not begin with the game mode')
assert(game.default_options['mode'] == 'deathmatch', 'The first build does not select Deathmatch mode')
assert(game.minimum_players == 2 && game.maximum_players == 8, 'Wrong lobby roster limits')
assert(game.options_error(game.default_options, player_count: 1), 'One player can start Deathmatch')
assert(game.options_error(game.default_options, player_count: 2).nil?, 'Two players cannot start Deathmatch')
repository = Object.new
repository.define_singleton_method(:players_for) { |session| session['__players'] }
repository.define_singleton_method(:event_id) { |event| event['__id'] }
repository.define_singleton_method(:actor_of) { |event, _| event['actor'] }
session = {'__players' => %w[Alice Bob], '__insertion_user' => 'Alice', 'options' => JSON.generate(game.default_options)}
replay = game.replay(session, [], repository)
visitor = GameSurfaces.build(game.surface_spec(replay, 'Charlie'))
assert(visitor.fields.last.label == 'Join game', 'Registered game does not expose Join game to a visitor')
joined = game.replay(session, [{'__id' => 1, 'actor' => 'Alice', '__insertion_user' => 'Alice', 'action' => 'dm_join', 'value' => 'Charlie'}], repository)
playing = GameSurfaces.reconcile(game.surface_spec(joined, 'Charlie'), previous: visitor)
assert(playing.spec.viewer == 2 && playing.fields.length == 1, 'Accepted entrant keeps spectator controls')
assert(game.rule_book.documents.map(&:text).join.include?('Join game'), 'Rules do not explain joining an active match')
puts 'PASS registered Deathmatch: table mode, minimum two, late visitor button and admission to live playfield'
