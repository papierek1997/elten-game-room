require_relative "../../../games/blackjack"
require_relative "../../../games/blackjack_dice"
require_relative "../../../games/dice_poker"
require_relative "../../support/blackjack"

include BlackjackChecksSupport
players = %w[A B C D E]
repo = Repository.new(players)
card_game = FixedDeck.new
card_game.first_cards = %w[TH 8H TS 8S TD 8D]
mismatches = []
[card_game, GameRoomGames::BlackjackDice.new, GameRoomGames::DicePoker.new].each do |game|
  cards = game == card_game
  poker = game.id == "dice_poker"
  unit = cards ? 2 : 1
  options = {"round_limit"=>1, "starting_chips"=>10, "stake"=>1}
  options["variant"] = "social" if cards
  options["scoring"] = "chips" if !cards && !poker
  options = game.new_game_options(options)
  session = {"options"=>JSON.generate(options)}
  events = [event(1, "A", "ante", poker ? "1" : "")]
  play = ->(user, action, value="") { events << event(events.length+1, user, action, value) }
  if poker
    players.each do |seat|
      play.call(seat, "roll", "6,6,6,6,6")
      play.call(seat, "stand", "1")
    end
  end
  # Contributions 1+2+3+3+3, only CDE contest the whole pot.
  %w[A B C D E B].zip(%w[fold raise raise call call fold], [0,1,2,2,2,0]).each do |seat, action, paid|
    play.call(seat, "bet", "#{action}|#{paid * unit}")
  end
  play.call("A", "deal", "1|#{'a'*32}") if cards
  unless poker
    %w[C D E].each do |seat|
      play.call(seat, "roll", "6,6") unless cards
      play.call(seat, "stand")
    end
  end
  play.call("A", "dealer") if cards
  replay = game.replay(session, events, repo)
  check(replay.accepted_events == events && replay.finished?, "#{game.id}: not settled: #{replay.state[:phase]}, #{replay.accepted_events.length}/#{events.size}")
  balances = ->(view) { view.state[:chips].values_at(*players) }
  expected = [9,8,11,11,11].map { |x| x * unit }
  mismatches << [game.id, balances.call(replay)] unless balances.call(replay) == expected
  archived = session.merge("options"=>JSON.generate(options.reject { |key,_| key == "combined_pots" }))
  old = game.replay(archived, events, repo)
  check(balances.call(old) == [9*unit,8*unit,11*unit+1,11*unit,11*unit-1], "#{game.id}: old replay changed")
  unless poker
    before = game.replay(session, events[0...-1], repo).state
    if cards
      before[:hands].each_value { |hands| hands.first[:cards] = %w[0:TH 0:8S 0:5D] }
      game.send(:social_settle, before, 100, [])
    else
      before[:totals] = players.to_h { |player| [player, 22] }
      game.send(:finish_auction_round, before, 100, [])
    end
    check(before[:chips].values == [10*unit]*5, "#{game.id}: all-bust refunds changed")
  end
end
check(mismatches.empty?, "Three-way tie lost to rounding: #{mismatches.inspect}")
puts "PASS folded stakes are not separate side pots"
