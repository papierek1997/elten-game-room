require_relative 'echo_compensation_data'

module GameRoomDeathmatch
  module EchoCompensation
    MAX_AMOUNT = 10**(MAX_BOOST_DB / 20.0) - 1.0

    def self.for(asset)
      AMOUNTS.fetch(asset, 0.0)
    end
  end
end
