require_relative '../../support/scientific_war_control'

game = GameRoomGames::ScientificWar.new
players = %w[Alice Bob Carol]
resolve = lambda do |ranks, trick: 20, last_card: nil|
  state = game.send(:initial_state, players, game.new_game_options('trick_limit' => 20))
  state[:trick] = trick
  # Carol can exercise the eight only with a pile left to swap.
  state[:piles]['Carol'] << state[:hands]['Carol'].delete('2D1')
  state[:reveals] = players.zip(ranks.zip(%w[H S D]).map { |rank, suit| "#{rank}#{suit}1" }).to_h
  state[:hands][last_card] = [state[:reveals].fetch(last_card)] if last_card
  history = []
  game.send(:resolve_trick, state, 7, history)
  [state, history]
end
%w[Q38 5Q8 883].each do |ranks|
  state, history = resolve.call(ranks.chars)
  raise 'Lost the normal ending at the chosen limit' unless state[:phase] == :finished
  raise 'Final trick announces a power or a war in a nonexistent following trick' if
    (history.map(&:text) + [state[:last_trick]]).any? { |s| s.include?('next trick') }
end
state, history = resolve.call(%w[Q 3 8], trick: 1)
raise 'Normal next-trick powers were silenced' unless state[:trick] == 2 &&
  (%i[spy_power three_power eight_power] - history.map(&:kind)).empty?
state, history = resolve.call(%w[K 3 8], trick: 1, last_card: 'Bob')
raise 'Eliminated participant was promised a next-trick ability' if history.any? { |h| h.kind == :three_power }
raise 'Eliminating one participant must not silence another' unless state[:eliminated]['Bob'] &&
  history.any? { |h| h.kind == :eight_power && h.actor == 'Carol' }
state, history = resolve.call(%w[K 3 8], last_card: 'Alice')
raise 'Final refilling altered the card count or invited the winner to play another hand' unless
  state[:phase] == :finished && state[:hands]['Alice'].size == 3 && history.none? { |h| h.kind == :refill }
current, history = resolve.call(%w[K 3 8], trick: 1, last_card: 'Alice')
raise 'Midgame refill no longer announced privately' unless history.any? { |h| h.kind == :refill && h.actor == 'Alice' && h.field == 'private' }
game.define_singleton_method(:history_entries_for_display) { |*| raise 'Last trick formatted the entire game' }
older = game.send(:entry, 4, '', :reveal, 'Obsolete')
next_move = game.send(:entry, 8, '', :turn, 'New turn')
view = GameRoomGames::Replay.new(players:%w[Replacement Bob Carol], state:current, history:[older] + history + [next_move])
%w[Bob Observer].each do |viewer|
  message = game.shortcut_feature_data(:round_summary, view, viewer).fetch(:message)
  raise 'Lost the name at the time of play' unless message.include?('Alice') && !message.include?('Replacement')
  raise 'Exposed a different turn or a private refill' if message.include?('Obsolete') || message.include?('New turn') ||
    history.any? { |line| line.field == 'private' && message.include?(line.text) }
end
state = game.send(:initial_state, players, game.normalize_options('trick_limit' => 20))
state[:hands]['Bob'].pop
history = []
game.send(:finish_by_limit, state, 87, history)
replay = GameRoomGames::Replay.new(players:players, state:state, winner:state[:winner], draw:state[:draw])
raise 'Limit settlement failed to distinguish the two tied players' unless replay.draw &&
  game.result_text(replay) == 'The trick limit was reached. The game ended in a draw between Alice, Carol.' &&
  history.last.text == 'The game ended in a draw between Alice, Carol.'
puts 'PASS final trick and eliminated seats are not promised unavailable powers; next-trick controls still announce them'
