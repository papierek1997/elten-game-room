require_relative '../../support/new_board_games'
require_relative '../../../lib/game_repository'

game = GameRoomGames::Ludo.new
players = %w[Alice Bob Carol Dave]
repo = GameRepository.new(nil, transport: Object.new)
session = {'__id'=>811, 'table_id'=>119, '__players'=>players, '__insertion_user'=>players.first,
  '__game_revision'=>1, 'options'=>JSON.generate(game.default_options)}
game.extend(Module.new do
  attr_reader :rolls, :rendered
  private
  def apply_roll!(*)
    @rolls = @rolls.to_i + 1
    super
  end
  def display_history_entry(*)
    @rendered = @rendered.to_i + 1
    super
  end
end)
event = ->(id, actor, action, value) {
  {'id'=>id, 'actor'=>actor, '__insertion_user'=>actor, 'action'=>action, 'value'=>value}
}
rows = (1..96).map { |i| event.call(i, players[(i-1)%4], 'roll', '2') }
log = view = nil
rows.each_with_index do |_, i|
  log = GameRoomSnapshot::Log.from_owned(rows.take(i+1), previous: log)
  view = game.replay(session, log, repo)
  game.history_entries_for_display(view, 'Bob', surface_state: {'player_labels'=>'colours'})
end
assert(view.accepted_events.size == rows.size, 'Expected one legal roll per row')
assert(game.rolls == rows.size, "Repeated rolls on append: #{game.rolls} for #{rows.size} events")
assert(game.rendered == view.history.size, "Previous entries reformatted: #{game.rendered} for #{view.history.size} entries")
names = game.history_entries_for_display(view, 'Bob', surface_state: {'player_labels'=>'names'})
colours = game.history_entries_for_display(view, 'Bob', surface_state: {'player_labels'=>'colours'})
assert(names[1].text.include?('Alice') && colours[1].text.include?('red'), 'Name and colour snapshots leaked')
assert(game.rendered == view.history.size * 2, 'Switching back redrew an unchanged view')

# Legacy moves must retain their original row identity and authenticated id.
tail = [event.call(97, 'Alice', 'roll', '1'), event.call(98, 'Alice', 'move', 'pawn=0')]
before = Marshal.dump(view.state)
incremental = game.incremental_replay(view, session, tail, repo)
assert(incremental && Marshal.dump(view.state) == before, 'Incremental replay changed its caller')
appended = GameRoomSnapshot::Log.from_owned(rows + tail, previous: log)
current = game.replay(session, appended, repo)
cold = GameRoomGames::Ludo.new.replay(session, rows + tail, repo)
assert(current.accepted_events.last == tail.last && current.state[:pawns].first.first == 0, 'Legacy move failed')
[current, incremental].each do |actual|
  assert(actual.state == cold.state && actual.history.to_a == cold.history.to_a &&
    actual.accepted_events.to_a == cold.accepted_events.to_a && actual.board == cold.board, 'Replay path mismatch')
end
correction = rows + tail
correction[0] = event.call(1, 'Bob', 'roll', '2')
corrected = game.replay(session, GameRoomSnapshot::Log.from_owned(correction), repo)
reference = GameRoomGames::Ludo.new.replay(session, correction, repo)
assert(corrected.accepted_events.to_a == reference.accepted_events && corrected.state == reference.state,
  'An invalidated prefix was trusted')
puts 'PASS Ludo: appended rolls, public labels, legacy movements, altered history and incremental ownership'
