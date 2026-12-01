module GameRoomTournaments
  # Keep immutable match identities; derive return seats from the first leg.
  module MatchOrder
    def self.first_legs(matches, key:)
      matches.each_with_object({}) do |row, by_roster|
        by_roster[row[key].sort] ||= row if row['leg'] == 1 && row[key]
      end
    end

    def self.players(matches, match, key: 'players', first_legs: nil)
      return match.fetch(key) unless match['leg'] == 2
      roster = match.fetch(key).sort
      first = first_legs ? first_legs[roster] : matches.find { |row| row['leg'] == 1 && row.fetch(key).sort == roster }
      (first || match).fetch(key).reverse
    end
  end
end
