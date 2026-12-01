require_relative '../../support/dealt_card_games'
require_relative '../../../lib/game_repository'

class CountedOrdinarySpades < GameRoomGames::Spades
  attr_accessor :applied_rows
  private def apply_replay_event(...)
    self.applied_rows = applied_rows.to_i + 1
    super
  end
end

table = GameRoomTest::DealtCardTable.new('spades', count: 4, options: {'team_size'=>2}, seed: 903)
until table.state[:phase] == :round_complete
  raise 'Spades fixture did not finish its first deal' if table.events.size > 57
  actor = table.replay.current_player
  choices = table.game.legal_actions(table.replay, actor)
  raise 'Ordinary move was rejected' unless table.act(actor, choices.find { |a| a['bid'] == 1 } || choices.fetch(0)) == :ok
end
users = table.replay.players
rows = table.events.map { |e| e.merge('__insertion_user'=>e.fetch('actor')) }
session = table.session.merge('__players'=>users, 'table_id'=>314, 'player_one'=>users.first)
repo = GameRepository.new(nil, transport: Object.new)
before = GameRoomSnapshot::EventLog.from_owned(rows[0...-1])
final = GameRoomSnapshot::EventLog.append_owned(before, rows.last(1))
game = CountedOrdinarySpades.new
game.replay(session, before, repo)
game.applied_rows = 0
warm = game.replay(session, final, repo)
raise 'A new play replayed old moves' unless game.applied_rows == 1
expected = GameRoomGames::Spades.new.replay(session, rows, repo)
raise 'Cached game or scoring differs from a cold deal' unless warm == expected && warm.state[:phase] == :round_complete
game.applied_rows = 0
raise 'Rereading an unchanged table replayed the deal' unless game.replay(session, final, repo) == expected && game.applied_rows.zero?
puts 'PASS Spades: ordinary full deal, scoring and speech match cold replay; one row per append and none per reread'
