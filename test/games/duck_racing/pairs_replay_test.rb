require_relative '../../support/duck_game_adapter'

include DuckGameAdapterTest
include GameRoomTest::Assertions

game = GameRoomGames::DuckRacing.new
players = %w[Alice Bob Carol Dave]
base = game.with_team_assignment({'pairs' => true, 'laps' => 1, 'challenges' => ['dice_duel']},
  players: players, seats: [0, 0, 1, 1])
h = Harness.new(count: 4, options: base, kind: 'dice_duel')
h.start(seed: 71)
200.times do
  replay = h.replay
  break if replay.finished?
  if (round = replay.state[:round])
    id = h.begin_round
    round = h.replay.state[:round]
    if round[:private]
      h.finish_private
    else
      raise 'Unexpected group game' unless round[:challenge][:kind] == 'dice_duel'
      seat = LOGIC::ChallengeEngine.current_turn(round.fetch(:engine))
      h.accept({'action'=>'input', 'challenge'=>id, 'input'=>{'kind'=>'roll', 'press_id'=>1}}, actor: players.fetch(seat))
    end
  else
    race = replay.state[:race]
    blocked = LOGIC::Race.blocked?(race[:racers].fetch(race[:turn]))
    h.accept({'action'=>'race', 'input'=>{'kind'=>blocked ? 'skip' : 'roll'}}, actor: blocked ? h.owner : replay.current_player)
  end
end
last = h.replay
assert(last.finished?, 'The paired race did not finish through the public action adapter')
cold = h.game.build_session_game.replay(h.session, h.events, h.repository)
assert_equal(h.events, cold.accepted_events)
assert_equal(last.winner, cold.winner)
assert_equal(h.game.standings_text(last), h.game.standings_text(cold))
assert_equal([h.game.result_text(last)], last.history.select { |line| line.kind == :result }.map(&:text))
result = game.tournament_result(last, options: base)
assert_equal([last.winner], result[:winners])
assert_equal(2, result[:scores].fetch(last.winner))

# A current name, a historical name, and a bot ID on a different physical
# table all represent the same original seat. No name is guessed from a label.
bot = GameRoomParticipants.bot_id(41, 1, name_token: 'pl01')
old = ['Alice', 'Bob', 'Carol', bot]
shuffled = [old[2], old[0], old[3], old[1]]
original = game.with_team_assignment(base, players: shuffled, seats: [1, 0, 1, 0])
h = Harness.new(count: 4, options: original)
h.session['__players'] = old.dup
h.start
before = h.replay
h.replace(1, 'Ewa')
after = h.replay
assert_equal(before.accepted_events, after.accepted_events)
assert_equal([0, 0, 1, 1], after.state[:race][:pairs].teams)
assert_equal(before.state[:race][:pairs].order, after.state[:race][:pairs].order)
assert(h.game.standings_text(after).include?('Alice and Ewa:'))
assert_equal(before.history.first.text, after.history.first.text)
assert_equal(nil, h.game.save_game_error(after))
saves, row = h.archive
native, restored = h.restore_native(saves, row)
fresh = native.replay('Alice')
assert(fresh.players.last != bot && GameRoomParticipants.bot?(fresh.players.last))
assert_equal(after.state[:race][:pairs], fresh.state[:race][:pairs])
assert_equal(fresh.players.last, JSON.parse(restored.fetch(:team_options)).fetch('team_players').fetch(2))
assert_equal(h.game.standings_text(after), h.game.standings_text(fresh))
native.submit_at({'action'=>'race', 'input'=>{'kind'=>'roll'}}, actor: 'Alice', at: h.now_ms + 25)
assert(native.replay('Alice').history.any? { |entry| entry.kind == :rolled })
puts 'PASS Duck pairs: complete match, both team members, tournament scores, substitution, saved race with a bot and next move'
