require 'digest'

module GameRoomGames
  module KrowaTowerScore
    # Tower scores predate progress snapshots. Keep the existing 64-hex field
    # and reserve a namespace for a pair of codes belonging to the same run.
    PREFIX = 'a80471b5205d8862'.freeze
    CODE = /\A#{PREFIX}([01])([0-9a-f]{47})\z/
    module_function

    def run_id(replay)
      commit = replay.accepted_events.find { |event| event['action'] == 'krowa_commit' }
      return unless commit

      # The first word commitment survives archive restore and seat remapping.
      Digest::SHA256.hexdigest("krowa-tower-run-v1:#{commit.fetch('value')}")
    end

    def code(id, finished:)
      "#{PREFIX}#{finished ? '1' : '0'}#{id[0, 47]}"
    end

    def in_progress?(code)
      CODE.match(code.to_s)&.[](1) == '0'
    end

    def identity(code)
      match = CODE.match(code.to_s)
      match ? "#{PREFIX}#{match[2]}" : code
    end
  end
end
