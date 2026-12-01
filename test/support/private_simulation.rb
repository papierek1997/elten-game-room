require_relative '../../lib/game_simulation'
require_relative '../../lib/hidden_submissions'

module GameRoomTest
  # A local vault for contract tests. Production simulations deliberately have
  # no account storage; these fixtures exercise real commit/reveal transitions.
  class PrivateSimulation < GameRoomSimulation::Environment
    # A fixture replays an existing table, not a game being configured now.
    # Early compact fixtures recorded options and seats instead of the envelope.
    def self.from_contract(game:, item:)
      players = item.fetch('players')
      session = item.fetch('session') do
        {'__id'=>1, 'table_id'=>1, 'game'=>game.id, 'options'=>JSON.generate(game.normalize_options(item.fetch('options'))),
          '__players'=>GameRoomParticipants.unique(players)}
      end
      from_snapshot(game:game, session:session, events:[], players:players, seed:item.fetch('seed'))
    end

    def initialize(**arguments)
      super
      @vault = HiddenSubmissions::Vault.new(HiddenSubmissions::MemoryStorage.new)
    end

    def context
      super.tap { |value| value.hidden_submissions = @vault }
    end
  end
end
