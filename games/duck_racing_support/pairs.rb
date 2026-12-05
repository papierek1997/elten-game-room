# frozen_string_literal: true

require_relative "board"

module GameRoomDuckRacing
  # Names can change after a substitution; teammates and turn order belong to seats.
  PairRace = Data.define(:teams, :order) do
    def self.from(assignment, players)
      return unless assignment
      new(assignment.seats_for(players).freeze,
        assignment.playing_order.map { |name| players.index { |player| GameRoomParticipants.same?(name, player) } }.freeze)
    end

    def members(team)
      teams.each_index.select { |seat| teams.fetch(seat) == team }
    end

    def allies?(first, second)
      teams.fetch(first) == teams.fetch(second)
    end

    def opposing_sides?(seats)
      seats.any? { |seat| !allies?(seats.first, seat) }
    end

    def next_seat(seat, step = 1)
      order.fetch((order.index(seat) + step) % order.size)
    end

    def completed(team, racers)
      members(team).sum { |seat| racers.fetch(seat)[:progress].div(Board::LENGTH) }
    end

    # Only full laps count. Two half laps are not a completed team lap.
    def goal_for(seat, racers, laps)
      partner = members(teams.fetch(seat)).find { |other| other != seat }
      2 * laps - racers.fetch(partner)[:progress].div(Board::LENGTH)
    end
  end
end
