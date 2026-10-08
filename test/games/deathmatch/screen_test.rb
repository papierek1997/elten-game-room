require_relative '../../support/ui'
require_relative '../../support/log'
class Program
  def self.server_app(**_options); end
end
require_relative '../../../__app'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/bot'
module Session
  class << self
    attr_accessor :name
  end
end

class DeathmatchScreenTransport
  attr_reader :calls, :events
  def initialize; @calls, @events = [], []; end
  def live_store?; true; end
  def append_game_action(**args)
    @calls << args
    args[:events].map do |command|
      event = {'__id' => @events.length + 1, '__insertion_user' => Session.name,
        '__controller' => args[:controller], '__authority_user' => 'Alice', 'actor' => args[:actor],
        'action' => command.action, 'value' => command.value, 'created_at' => 100 + @events.length}
      @events << event
      event
    end
  end
end

def assert(value, message); raise message unless value; end
def deathmatch_role_label(player, *roles)
  translated = roles.map do |role|
    role.is_a?(Integer) ? GameRoomLocalization.translate('%{points} points') % {points: role} : GameRoomLocalization.translate(role)
  end
  GameRoomLocalization.translate('%{user}, %{roles}') % {user: player, roles: translated.join(', ')}
end
Session.name = 'Alice'
[%w[Alice Bob], %w[Bob Dan]].each do |players|
  members = (['Alice', 'Carol'] + players).uniq
  harness = DeathmatchClientTest::Harness.new(players: players, viewers: members,
    engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) },
    bot_factory: ->(seat) { GameRoomDeathmatch::Bot.new(seat) }, native: true)
  transport = DeathmatchScreenTransport.new
  repository = GameRepository.new(Program.new, transport: transport, server_tables: {})
  game = GameRoomGames::Deathmatch.new
  session = {'__id' => 300, 'table_id' => 20, '__players' => players.dup, '__insertion_user' => 'Alice',
    'player_one' => players.first, 'options' => JSON.generate(game.default_options)}
  screen = GameScreen.allocate
  {game: game, repository: repository, session: session, table_owner: 'Alice',
    table: {'__id' => 20}, pending_event_ids: [], game_client: harness.clients['Alice'],
    room_snapshot: Struct.new(:members, :bots, :observers).new(members, [], [])}.each do |key, value|
    screen.instance_variable_set("@#{key}", value)
  end
  screen.define_singleton_method(:network_task) { |_title, **_options, &work| work.call }
  screen.define_singleton_method(:action_time) { 100 + transport.events.length }
  replay = game.replay(session, [], repository)
  assert(screen.send(:room_user_items, replay).find { |row| row.participant == 'Carol' }.label == deathmatch_role_label('Carol', 'observer', 'will play in the next game'), 'Unaccepted visitor was presented as a player')
  harness.clients.each { |name, client| client.before_wait(replay, name) }
  harness.advance(50)
  harness.surfaces['Carol'].on_deathmatch_command.call('join')
  harness.advance(15)
  assert(screen.send(:action_context).local_data['deathmatch_join'] == 'Carol', 'GameScreen dropped the authenticated join request')
  assert(screen.send(:automatic_action_due?, replay), 'GameScreen did not wake for a late admission')
  assert(screen.send(:perform_automatic_action, replay), 'GameScreen did not persist late admission')
  assert(transport.calls.last[:actor] == players.first, 'Admission used a visitor as framework action actor')
  assert(transport.calls.last[:controller] == (players.first != 'Alice'), 'Observer owner bypassed the controller route')
  replay = game.replay(session, transport.events, repository)
  assert(replay.players == players + ['Carol'], 'The actual screen write did not admit Carol')
  label = screen.send(:room_user_items, replay).find { |row| row.participant == 'Carol' }.label
  assert(label == deathmatch_role_label('Carol', 'player', 0), "Accepted entrant is not presented as a player: #{label}")
  assert(repository.players_for(session) == players, 'Presentation mutated the immutable start roster')
  harness.clients.each { |name, client| client.before_wait(replay, name) }
  harness.advance(20)
  assert(harness.clients['Alice'].context_data['deathmatch_join'].nil?, 'Accepted admission was not acknowledged')
  engine = harness.clients['Alice'].engine
  engine.players.each { |player| player.shield_left = 0 }
  engine.players[2].x, engine.players[2].y, engine.players[2].angle = 4, 2, 0
  engine.players[0].x, engine.players[0].y = 4, 5
  engine.players[1].x, engine.players[1].y = 28, 20
  harness.surfaces['Carol'].controls[:fire] = true
  100.times do
    harness.advance
    break if harness.clients['Alice'].context_data['deathmatch_kill']
  end
  assert(screen.send(:action_context).local_data['deathmatch_kill'] == '1:2:0', 'The admitted player could not score through real simulation')
  assert(engine.players[2].ammo == 35 && engine.players[0].health == 0, 'The full-health entrant kill did not require exactly fifteen hits')
  assert(screen.send(:automatic_action_due?, replay), 'GameScreen did not notice the real kill')
  assert(screen.send(:perform_automatic_action, replay), 'GameScreen rejected the real kill')
  assert(screen.instance_variable_get(:@pending_event_ids) == [transport.events.last['__id']], 'Kill skipped durable pending confirmation')
  replay = game.replay(session, transport.events, repository)
  assert(replay.state[:scores] == [0, 0, 1] && replay.state[:deaths] == [1, 0, 0], 'GameScreen scored the wrong seat')
  assert(screen.send(:room_user_items, replay).find { |row| row.participant == 'Carol' }.label == deathmatch_role_label('Carol', 'player', 1), 'Entrant presentation lost the durable score')
  harness.clients.each { |name, client| client.before_wait(replay, name) }
  assert(harness.clients['Alice'].context_data['deathmatch_kill'].nil?, 'Persisted kill remained pending')
  Session.name = 'Carol'
  assert(!screen.send(:automatic_action_due?, replay), 'Late entrant became the durable host authority')
  Session.name = 'Alice'
  game = GameRoomGames::TicTacToe.new
  screen.instance_variable_set(:@game, game)
  room = screen.instance_variable_get(:@room_snapshot)
  room.observers << 'Carol'
  replay = game.replay(session, [], repository)
  expected = RoomPresentation.game_users(room: room, game: game, replay: replay,
    players: repository.players_for(session), owner: 'Alice', options: game.options_from_json(session['options']))
  assert(screen.send(:room_user_items, replay).map(&:label) == expected.map(&:label), 'Ordinary game participant roles changed')
  assert(screen.send(:room_user_items, replay).find { |row| row.participant == 'Carol' }.label == deathmatch_role_label('Carol', 'observer'), 'Ordinary observer was promoted to player')
  puts 'PASS ordinary TicTacToe GameScreen participant labels remain unchanged'
  harness.close
end
puts 'PASS actual GameScreen -> GameRepository -> replay: authenticated late join, real entrant kill, acknowledgement and observer-owner route'
