module GameRoomGames
  module FrenchTarotScoring
    module_function

    # Use half-points so no binary floating point enters settlement.
    TARGET = [112, 102, 82, 72].freeze
    CONTRACTS = {petite: 1, pousse: Rational(3, 2), garde: 2, garde_sans: 4, garde_contre: 6}.freeze

    def oudler?(card)
      suit, rank = card
      suit == :excuse || (suit == :trump && [1, 21].include?(rank))
    end

    def half_points(card)
      suit, rank = card
      return 9 if oudler?(card)
      return 1 if suit == :trump
      {14=>9, 13=>7, 12=>5, 11=>3}.fetch(rank, 1)
    end

    def contract_value(cards, contract, compensation: 0)
      margin = cards.sum { |card| half_points(card) } + compensation - TARGET.fetch(cards.count { |card| oudler?(card) })
      sign = margin.negative? ? -1 : 1
      sign * (50 + margin.abs) * CONTRACTS.fetch(contract)
    end

    # Half-points credited to each seat in trick order. Before the final
    # trick the Fool's owner keeps four points; the taker gets the half-point.
    def misere_penalties(cards, winner:, last:)
      points = Array.new(cards.size, 0)
      cards.each_with_index do |card, seat|
        if card.first == :excuse && !last && seat != winner
          points[seat] += 8
          points[winner] += 1
        else
          points[winner] += half_points(card)
        end
      end
      points
    end
  end
end
