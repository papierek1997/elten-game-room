require_relative "belote_trick"

module GameRoomGames
  module BeloteBot
    module_function

    def bid(choices, hand, upcard)
      suits = choices - [:pass]
      return :pass if suits.empty?
      value = ->(suit) { BeloteTrick.points((hand + [upcard]).select { |card| card.first == suit }, suit) }
      best = suits.max_by(&value)
      value.call(best) >= 20 ? best : :pass
    end

    def strength(hand, suit)
      trumps = hand.select { |card| card.first == suit }
      outside = hand.reject { |card| card.first == suit }.group_by(&:first)
      value = BeloteTrick.points(trumps, suit) + (trumps.size - 2) * 5
      value += 8 if trumps.any? { |_, rank| rank == 12 } && trumps.any? { |_, rank| rank == 13 }
      outside.each_value do |cards|
        value += 7 if cards.any? { |_, rank| rank == 14 }
        value += 3 if cards.any? { |_, rank| rank == 10 } && cards.any? { |_, rank| rank == 14 }
      end
      value
    end

    def certain_defeat?(hand, trump, contract)
      trumps = hand.select { |suit, _| suit == trump }.map(&:last)
      winners = BeloteTrick::TRUMP.reverse.take_while { |rank| trumps.include?(rank) }
      guaranteed = BeloteTrick.points(winners.map { |rank| [trump, rank] }, trump)
      # Only our own top trumps are irrevocable. Unless we hold half of
      # the marriage, the declarers may still add twenty before comparison.
      bonus = trumps.include?(12) || trumps.include?(13) ? 0 : 20
      ceiling = 162 - guaranteed + bonus
      ceiling < contract || ceiling <= guaranteed
    end

    def certain_contract?(hand, trump, contract)
      trumps = hand.filter_map { |suit, rank| rank if suit == trump }
      winners = BeloteTrick::TRUMP.reverse.take_while { |rank| trumps.include?(rank) }.size
      # Seven top trumps leave at most one trick to the opponents. Even if
      # it is the last, it is worth at most three outside aces, a ten and
      # ten for the last trick. Both halves of the trump marriage are ours;
      # the guarantee needs no declaration or knowledge of anyone else's hand.
      return false if winners < 7
      contract <= (winners == 8 ? 162 : 162 - (3 * 11 + 10 + 10))
    end

    def play(legal, trump, trick: [], partner_winning: false)
      strength = ->(card) { suit, rank = card; [suit == trump ? 1 : 0, (suit == trump ? BeloteTrick::TRUMP : BeloteTrick::NORMAL).index(rank)] }
      return legal.min_by(&strength) if trick.empty?
      winning, losing = legal.partition { |card| BeloteTrick.winner(trick + [card], trump) == trick.size }
      # Feed points to a winning partner instead of overtaking them. If the
      # trick is inevitably ours, shed a high card; otherwise win cheaply.
      return losing.max_by { |card| [BeloteTrick.points([card], trump), strength.call(card)] } if partner_winning && !losing.empty?
      return legal.max_by(&strength) if winning.size == legal.size
      return winning.min_by(&strength) unless winning.empty?
      legal.min_by { |card| [BeloteTrick.points([card], trump), strength.call(card)] }
    end
  end
end
