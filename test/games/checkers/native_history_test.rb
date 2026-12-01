require_relative '../../support/new_board_games'
require_relative '../../../lib/game_snapshot'

game = GameRoomGames::Checkers.new
repo = NewGamesRepository.new(%w[Alice Bob])
def repo.replay_authentication_identity; :native_checkers; end
session = {'options'=>JSON.generate('board_size'=>12)}
rows = []
plain = game.replay(session, rows, repo)
24.times do |index|
  who = plain.current_player
  moves = game.legal_actions(plain,who)
  plain = append_surface_action(game,session,repo,rows,plain,who,moves.fetch(index*7 % moves.size))
end
expected = plain
applied = translated = 0
game.define_singleton_method(:apply_move!) { |*args| applied += 1; super(*args) }
game.define_singleton_method(:checkers_move_history_text) do |data, notation:|
  translated += 1 if notation == 'algebraic'
  super(data,notation:notation)
end
style = {surface_state: {'coordinate_label_set'=>'algebraic'}}
prefix = GameRoomSnapshot::EventLog.from_owned(GameRoomSnapshot.copy(rows[0...-1]))
old = game.replay(session,prefix,repo)
old_letters = game.history_entries_for_display(old,'Alice',**style)
applied = translated = 0
game.history_entries_for_display(game.replay(session,prefix,repo),'Bob',**style)
raise "Same receipt replayed #{applied} turns and translated #{translated} moves" unless applied.zero? && translated.zero?
next_log = GameRoomSnapshot::EventLog.append_owned(prefix,GameRoomSnapshot.copy(rows.last(1)))
fresh = game.replay(session,next_log,repo)
letters = game.history_entries_for_display(fresh,'Observer',**style)
raise "Append replayed #{applied} and formatted #{translated} moves" unless applied==1 && translated==1
raise 'Incremental result changed the board or the previous view' unless fresh == expected && old_letters.size + 1 == letters.size
raise 'Numeric notation was replaced' unless game.history_entries_for_display(fresh,'Alice') == expected.history
[rows[4],rows.last].each do |row|
  who = 'Observer'
  raise 'Spoken and displayed moves differ' unless game.describe_event_for_display(row,repo,fresh,who,**style) ==
    letters.find { |entry| entry.kind==:move && entry.event_id==row['id'] }.text
end
corrected = GameRoomSnapshot.copy(rows)
corrected[4]['actor']='Observer'
fixed = game.replay(session,GameRoomSnapshot::EventLog.from_owned(corrected),repo)
oracle = GameRoomGames::Checkers.new
cold = oracle.replay(session,corrected.to_a,repo)
raise 'Same-ID edit retained the old board or notation' unless fixed==cold &&
  game.history_entries_for_display(fixed,'Bob',**style)==oracle.history_entries_for_display(cold,'Bob',**style)
puts 'PASS Checkers: native same/append/corrected board and score, historic numeric and algebraic moves'
