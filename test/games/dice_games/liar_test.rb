require_relative "../../support/dice_games"
require_relative "../../../games/liars_dice"
include DiceGamesSupport

game = GameRoomGames::LiarsDice.new
players = %w[Alice Bob Carol]
repo = DiceGamesSupport::Repository.new(players)
session = dice_session(game, variant: "rdr", starting_dice: 1)
seeds = players.each_with_index.to_h { |player, i| [player, (i+1).to_s * 32] }
nonce = 'f'*32
server = 'a'*32
commits = players.map.with_index do |player, index|
  scope = {session_id:19,round:1,players:players}
  digest = HiddenSubmissions::Commitment.create(GameRoomLiarsDiceSecrets.payload(scope,player,seeds[player]), nonce: nonce).first
  dice_event(index+1, player, 'commit', '1:'+GameRoomLiarsDiceSecrets.encode(digest))
end
events = commits + [dice_event(4, 'Alice', 'deal', '1:'+server)]
replay = game.replay(session, events, repo)
check(replay.state[:phase] == :bidding && replay.state[:reveals].empty?, "Hidden dice leaked before a challenge")
copied = commits[1].merge('value'=>commits[0]['value'])
check(game.replay(session,[commits.first,copied],repo).accepted_events == [commits.first], "Copied seat commitment accepted")
check(!JSON.generate(replay.state).include?(seeds['Alice']), "Secret appears in public replay")
early_reveal = dice_event(5, 'Alice', 'reveal', '1:'+GameRoomLiarsDiceSecrets.encode(seeds['Alice']+nonce))
check(game.replay(session, events+[early_reveal], repo).accepted_events == events, "Premature reveal accepted")
all_dice = players.flat_map { |player| GameRoomLiarsDiceRules.dice(server, seeds[player], 1) }
face = all_dice.first
quantity = all_dice.count(face)
events << dice_event(5, 'Alice', 'bid', "1:0:#{quantity}:#{face}")
before = game.replay(session, events, repo)
check(game.action_for({'action'=>'bid','round'=>1,'bid_index'=>0,'quantity'=>3,'face'=>6}, before, 'Bob').first == :invalid, "Stale bid accepted")
check(game.action_for({'action'=>'exact','round'=>1,'bid_index'=>1}, before, 'Carol').first == :not_your_turn, "Out-of-turn RDR exact call")
events << dice_event(6, 'Bob', 'exact', '1:1')
forged = dice_event(7, 'Alice', 'reveal', '1:'+GameRoomLiarsDiceSecrets.encode('e'*32+nonce))
check(game.replay(session, events+[forged], repo).accepted_events == events, "Forged reveal accepted")
players.each { |player| events << dice_event(events.size+1, player, 'reveal', '1:'+GameRoomLiarsDiceSecrets.encode(seeds[player]+nonce)) }
finished = game.replay(session, events, repo)
check(finished.finished? && finished.winner == 'Bob' && finished.state[:counts] == {'Alice'=>0,'Bob'=>1,'Carol'=>0}, "RDR exact call did not penalize every opponent")
check(finished.accepted_events == events && finished.state[:answer_cleanup][:receipts].values.first.size == 3, "Disclosure receipts missing")
# An unchanged public prefix may be reused, but the new disclosure still
# has to match that seat's original commitment before score or cleanup.
repo.define_singleton_method(:replay_authentication_identity) { :unchanged_test_seats }
prefix = GameRoomSnapshot::EventLog.from_owned(events[0...-1].map(&:dup))
whole = GameRoomSnapshot::EventLog.from_owned(prefix.dup << events.last.dup, previous: prefix)
renderer = GameRoomGames::LiarsDice.new
before_last = renderer.replay(session, prefix, repo)
check(before_last.state[:reveals].keys.sort == %w[Alice Bob] && !before_last.finished?, 'Undisclosed cup became visible')
transitions = checks = 0
meter = TracePoint.new(:call) do |t|
  transitions += 1 if t.self.equal?(renderer) && t.method_id == :apply_event
  checks += 1 if t.self.equal?(HiddenSubmissions::Commitment) && t.method_id == :valid?
end
last = meter.enable { renderer.replay(session,whole,repo) }
check([last.state,last.history,last.accepted_events] == [finished.state,finished.history,finished.accepted_events], 'Cold and warm public results differ')
check(transitions == 1 && checks == 1, "One new disclosure ran #{transitions} game actions and #{checks} verifications")
meter.enable { renderer.replay(session,whole,repo) }
check(transitions == 1 && checks == 1, 'Reading the finished result repeated past disclosures')
changed = whole.dup
changed[-2] = changed[-2].merge('value'=>forged.fetch('value'))
corrected = renderer.replay(session,GameRoomSnapshot::EventLog.from_owned(changed,previous:whole),repo)
check(!corrected.finished? && corrected.state[:reveals].keys.sort == %w[Alice Carol] &&
  corrected.state[:answer_cleanup][:receipts].values.all? { |seats| !seats.key?('bob') },
  'Changing the earlier published disclosure retained an old score, cup or cleanup receipt')
check(game.round_timing_event_ids(finished, repository: repo) == [4, events.last['id']], "Final Liar's Dice round duration lost its boundaries")
check(game.eliminated_from_game?(finished, 'Carol'), "Permanent elimination not exposed")

perudo = dice_session(game, variant: 'perudo', starting_dice: 2, calza: true)
perudo_events = commits + [dice_event(4, 'Alice', 'deal', '1:'+server), dice_event(5, 'Alice', 'bid', '1:0:6:6')]
perudo_replay = game.replay(perudo, perudo_events, repo)
check(game.legal_actions(perudo_replay, 'Carol').any? { |input| input['action'] == 'exact' }, "Out-of-turn Calza unavailable")
check(game.action_for({'action'=>'exact','round'=>1,'bid_index'=>1}, perudo_replay, 'Carol').first == :ok, "Out-of-turn Calza rejected")
perudo_events << dice_event(6, 'Bob', 'challenge', '1:1')
players.each { |player| perudo_events << dice_event(perudo_events.size+1, player, 'reveal', '1:'+GameRoomLiarsDiceSecrets.encode(seeds[player]+nonce)) }
after = game.replay(perudo, perudo_events, repo)
check(game.round_timing_event_ids(after, repository: repo) == [4, perudo_events.last['id']], "Completed round clock advances while awaiting new dice")
check(after.state[:counts]['Alice'] == 1 && after.state[:starter] == 'Alice' && after.state[:palifico] && after.state[:palifico_used] == ['Alice'], "First one-die loss did not start Palifico")
check(game.participant_replacement_error(game.replay(perudo, commits.take(1), repo), player: 'Alice') != nil, "Pending secret replacement allowed")
check(game.participant_replacement_error(game.replay(perudo, commits.take(1), repo), player: 'Bob').nil?, "Other person's secret blocked an unrelated replacement")
check(game.save_game_error(game.replay(perudo, [], repo)).nil?, "Empty private phase cannot be saved")
check(game.save_game_error(perudo_replay), "Pending private secrets can be saved")
check(game.validation_error({'starting_dice'=>0}), "Zero starting dice accepted")

# With the fixed seeds the cups are [6,1], [2,5], [1,5]. The first
# die is Alice's only one in Palifico. Commit afresh on each turn.
next_round = lambda do |round, actions|
  append = lambda do |actor, action, details|
    perudo_events << dice_event(perudo_events.size + 1, actor, action, "#{round}:#{details}")
  end
  players.each do |player|
    scope = {session_id: 19, round: round, players: players}
    payload = GameRoomLiarsDiceSecrets.payload(scope, player, seeds[player])
    digest = HiddenSubmissions::Commitment.create(payload, nonce: nonce).first
    append.call(player, 'commit', GameRoomLiarsDiceSecrets.encode(digest))
  end
  append.call('Alice', 'deal', server)
  actions.each { |action| append.call(*action) }
  players.each { |player| append.call(player, 'reveal', GameRoomLiarsDiceSecrets.encode(seeds[player] + nonce)) }
  replay = game.replay(perudo, perudo_events, repo)
  check(replay.accepted_events == perudo_events, "Rejected legal Perudo move in round #{round}")
  replay.state
end
restored = next_round.call(2, [['Alice', 'bid', '0:1:5'], ['Bob', 'bid', '1:2:5'], ['Alice', 'exact', '2']])
check(restored[:counts]['Alice'] == 2 && !restored[:palifico], 'Calza did not restore the lost die')
full = next_round.call(3, [['Alice', 'bid', '0:3:6'], ['Carol', 'exact', '1']])
check(full[:counts].values == [2, 2, 2] && full[:starter] == 'Alice', 'Full Calza exceeded the cap or changed the starter')
again = next_round.call(4, [['Alice', 'bid', '0:6:6'], ['Bob', 'challenge', '1']])
check(again[:counts]['Alice'] == 1 && !again[:palifico] && again[:palifico_used] == ['Alice'],
  'A second reduction to one die repeated Palifico')
puts "Liar's dice: secrecy, premature/forged reveals, RDR exact result, out-of-turn Calza, Palifico, stale bids, private guards and cleanup receipts passed"
