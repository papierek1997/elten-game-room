require_relative '../../games/deathmatch'
require_relative '../../lib/deathmatch/match_log'

module DeathmatchMatchLogTest
  class Storage
    attr_reader :documents, :scheduled
    def initialize; @documents, @scheduled = [], []; end
    def submit(document, periodic: false); (periodic ? @scheduled : @documents) << document; end
    def cancel; @scheduled.clear; end
    def last; @documents.last; end
  end

  class Repository
    def players_for(session); session.fetch('__players'); end
    def event_id(event); event.fetch('__id'); end
    def actor_of(event, _session); event.fetch('__insertion_user'); end
  end

  def self.session(mode = 'deathmatch', players: %w[Alice Bob])
    {'__players' => players, '__initial_players' => players, 'table_id' => 20, 'player_one' => 'Alice',
      'options' => JSON.generate('mode' => mode, 'map' => 'arena', 'frag_limit' => 0, 'round_limit' => 5)}
  end

  def self.event(action, value, id)
    {'__id' => id, '__insertion_user' => 'Alice', 'action' => action, 'value' => value, 'created_at' => 1000 + id}
  end

  def self.replay(events = [], mode: 'deathmatch', session: self.session(mode))
    GameRoomGames::Deathmatch.new.replay(session, events, Repository.new)
  end

  def self.recorder(storage, clock: -> { 0.0 }, **extra)
    GameRoomDeathmatch::MatchLog.new(program: Object.new, match_id: 'a' * 24, viewer: 'Alice',
      initial_players: %w[Alice Bob], clock: clock, storage: storage, server_started_at: 1000, **extra)
  end

  def assert(condition, message)
    raise message unless condition
  end
end
