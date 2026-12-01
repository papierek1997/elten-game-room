require_relative '../support/new_board_games'

players = %w[Carol Bob]
session = {'__id'=>742, '__players'=>players, '__initial_players'=>%w[Alice Bob], 'options'=>'{}',
  '__seat_changes'=>[{'id'=>2,'players'=>players}]}
events = [{'id'=>1,'action'=>'place','value'=>'3,2','actor'=>'Alice'}]
game = GameRoomGames::Reversi.new
repo = NewGamesRepository.new(players)
original = game.replay(session, events, repo)
assert(original.accepted_events == events && original.history.last.text.start_with?('Alice,'), 'Fixture must include a pre-replacement move')
GameRoomLocalization.boot(host_language: 'pl', settings: {})
translated = game.replay(session, events, repo)
cold = game.class.new.replay(session, events, repo)
assert(original.history.last.text != cold.history.last.text && translated.history == cold.history,
  'After switching languages, the pre-replacement move remained in the old language')

# Same raw game row, but a newly resolved controller after reconnect. A
# previously accepted old move must not persist solely in the history UI.
repo.define_singleton_method(:actor_of) { |row, _session=nil| 'Bob' }
changed = game.replay(session, events, repo)
assert(changed.accepted_events.empty? && changed.history == game.class.new.replay(session, events, repo).history,
  'The old controller left an action in the historical transcript that the model no longer accepts')
puts 'PASS historical seat segments follow the current locale and resolved event actor'
