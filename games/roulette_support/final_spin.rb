require_relative '../../lib/roulette_bets'

module GameRoomGames
  # On the last casino spin, only an opponent's public balance and bets
  # matter. Margins are half-chips; a player can wager only whole chips.
  class RouletteFinalSpin
    def initialize(wheel, margins)
      @wheel, @margins = wheel, margins
    end

    def score(bet = nil, amount = 0)
      @margins.each_with_index.sum do |margin, number|
        final = bet ? margin + amount * gain(bet, number) : margin
        (final <=> 0) + 1
      end
    end

    def best_amount(bet, maximum)
      return 1 if maximum == 1
      score, changes = 0, Hash.new(0)
      @margins.each_with_index do |margin, number|
        step = gain(bet, number)
        score += ((margin + step) <=> 0) + 1
        next if step.zero?
        # A wheel result changes rank only at a tie or when crossing it.
        # Test those two adjacent integer stakes, never the entire bankroll.
        crossing = (-margin).div(step)
        [crossing, crossing + 1].each do |amount|
          next unless amount.between?(2, maximum)
          after = margin + amount * step
          changes[amount] += (after <=> 0) - ((after - step) <=> 0)
        end
      end
      best, stake = score, 1
      changes.sort.each do |amount, delta|
        score += delta
        best, stake = score, amount if score > best
      end
      stake
    end

    private

    def gain(bet, number)
      GameRoomRouletteBets.payout(bet, 2, number, @wheel) - 2
    end
  end
end
