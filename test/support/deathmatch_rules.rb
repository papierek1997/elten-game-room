module Session
  class << self
    attr_accessor :name
  end
end

module DeathmatchRulesTest
  class Transport
    attr_reader :writes

    def initialize
      @writes = []
    end

    def append_game_action(session:, sequence:, events:, actor:, controller:)
      @writes << {session: session, actor: actor, controller: controller}
      events.each_with_index.map do |command, index|
        DeathmatchRulesTest.event(command.action, command.value, id: sequence + index + 1,
          author: Session.name, actor: actor, owner: session['__table_owner'] || session['__insertion_user'], controller: controller)
      end
    end
  end

  def self.session(players: %w[Alice Bob], owner: 'Alice', options: {})
    {'__id' => 7, 'table_id' => 9, '__players' => players, '__insertion_user' => owner,
      'player_one' => players.first, 'options' => JSON.generate(options)}
  end

  def self.event(action, value, id: 1, author: 'Alice', actor: author, owner: 'Alice', controller: false)
    {'__id' => id, '__insertion_user' => author, '__authority_user' => owner, 'actor' => actor,
      '__controller' => controller, 'action' => action, 'value' => value, 'created_at' => 100 + id}
  end

  def self.context(owner: 'Alice', join: nil, kill: nil)
    GameRoomGames::ActionContext.new(table_owner: owner,
      local_data: {'deathmatch_join' => join, 'deathmatch_kill' => kill})
  end
end
