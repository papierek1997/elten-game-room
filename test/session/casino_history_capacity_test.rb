require_relative '../support/session_runner'
require_relative '../../games/blackjack'
require_relative '../../games/roulette'
require_relative '../support/blackjack'

include BlackjackChecksSupport
[GameRoomGames::Blackjack.new, GameRoomGames::Roulette.new].each do |game|
  check(!game.session_history_capacity(game.default_options), "Do not enlarge short #{game.id} games")
  players = %w[A B C D E F G H].take(game.maximum_players)
  options = game.new_game_options(game.table_creation_options("starting_chips"=>10_000, "round_limit"=>100))
  check(!game.options_error(options, player_count:players.size), "Invalid #{game.id} setup")
  events = []
  emit = ->(actor, action, value="") { events << event(events.length+1, actor, action, value) }
  if game.id == "blackjack"
    emit.call("A", "ante")
    players.first(5).each { |p| emit.call(p, "bet", "check|0") }
    # Last actor raises; after four calls, the next person reopens the betting.
    seats = players.rotate(-1).cycle
    7.times do |index|
      emit.call(seats.next, "bet", index.zero? ? "raise|2" : "raise|4")
      (index == 6 ? 5 : 4).times { emit.call(seats.next, "bet", "call|2") }
    end
  else
    players.each do |p|
      5.times { |i| emit.call(p, "bet", "1|n#{i+1}|1") }
      emit.call(p, "ready", "1")
    end
    emit.call("A", "spin", "17")
  end
  json = JSON.generate(options)
  replay = game.replay({"options"=>json}, events, Repository.new(players))
  check(replay.accepted_events == events, "#{game.id}: invalid action #{replay.accepted_events.length+1}")
  required = events.size * 100
  limit = game.session_history_capacity(options) || GameRoomLiveSessionStore::STACK_ENTRIES
  check(limit > required && limit <= 32_768, "#{game.id} needs more than #{required} rows, got #{limit}")
  check(game.session_history_capacity(game.options_from_json(json)) == limit, 'Restoring lost the extended history')
end
puts 'PASS casino table history: accepted betting decisions and round budgets'
