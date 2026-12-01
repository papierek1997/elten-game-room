require_relative '../../support/new_board_games'
require_relative '../../../games/mancala'

game = GameRoomGames::Mancala.new
players = %w[Carol Bob]
repo = NewGamesRepository.new(players)
session = {'__id'=>541, '__players'=>players, '__initial_players'=>%w[Alice Bob],
  '__seat_changes'=>[{'id'=>2,'players'=>players}], 'options'=>JSON.generate(game.default_options)}
events = [{'id'=>1,'action'=>'sow','value'=>'0','actor'=>'Alice'},
          {'id'=>3,'action'=>'sow','value'=>'2','actor'=>'Bob'}]
replay = game.replay(session, events, repo)
assert(replay.accepted_events == events, 'Both ordinary sowings must be accepted around the seat change')
{'Carol'=>'A1','Bob'=>'F2','Observer'=>'A1'}.each do |viewer, expected|
  first = game.history_entries_for_display(replay, viewer).find { |e| e.kind == :sow && e.event_id == 1 }
  assert(first.actor == 'Alice' && first.field == expected, "#{viewer}: historical Alice sowed on #{first.field}, expected #{expected}")
  rendered = 0
  game.define_singleton_method(:seed_count) { |n| rendered += 1; super(n) }
  assert(game.describe_event(events.first, repo, replay, viewer) == [first.text], 'Event and history perspectives disagree')
  assert(rendered == 1, 'Speaking one sowing formatted another move')
  game.singleton_class.remove_method(:seed_count)
end
puts 'PASS historical sowings keep their original authors and seats and format only the spoken event'
