require_relative '../../support/card_timeouts'
require_relative '../../support/snapshot_work'
require_relative '../../../lib/game_repository'

class CountedCardPoker < GameRoomGames::Poker
  attr_accessor :applied_rows
  private def apply_replay_event(...)
    self.applied_rows = applied_rows.to_i + 1
    super
  end
end

repo = GameRepository.new(nil, transport: Object.new)
%w[holdem draw].product([0, 30]).each do |variant, limit|
  trial = TimedCardCase.new(GameRoomGames::Poker.new,
    {'variant'=>variant, 'draw_uses_blinds'=>true, 'thinking_time'=>limit, 'blind_interval'=>'never'}, %w[A B])
  5.times do
    actor = trial.replay.current_player
    trial.act(trial.game.legal_actions(trial.replay, actor).find { |a| a['action'] == 'fold' })
    trial.context.now += 6
    trial.act({'kind'=>'command', 'action'=>'deal'}, 'A')
  end
  if limit > 0
    trial.timeout
  else
    trial.act(trial.game.legal_actions(trial.replay, trial.replay.current_player).find { |a| a['action'] == 'call' })
  end
  rows = trial.events.map { |e| e.merge('__insertion_user'=>e.fetch('actor')) }
  session = trial.session.merge('__players'=>%w[A B], 'table_id'=>314, 'player_one'=>'A')
  before = GameRoomSnapshot::EventLog.from_owned(rows[0...-1])
  full = GameRoomSnapshot::EventLog.from_owned(rows, previous: before)
  probe = CountedCardPoker.new
  previous = probe.replay(session, before, repo)
  probe.applied_rows = 0
  after = GameRoomTest::SnapshotWork.without_prefix_walk do
    probe.replay(session.merge('__game_revision'=>200), full, repo)
  end
  assert(probe.applied_rows == 1, "#{variant}/#{limit}: append applied #{probe.applied_rows} old/new rows")
  assert(after.accepted_events == full && after.accepted_events.last.equal?(full.last), 'Clock decoding replaced an accepted row')
  assert(after == GameRoomGames::Poker.new.replay(session, rows, repo), 'Warm projection changed the cards, money, clock or speech')
  # Old hands still inform the bot's opponent model, but must not be scanned
  # from the beginning just to recover the price of this hand's bets.
  raw = after.dup
  raw.history = Array.new(after.history)
  fields = GameRoomGames::Poker.new.send(:poker_public_ranges, raw)
  full_scans = 0
  meter = TracePoint.new(:c_call) do |ev|
    full_scans += 1 if ev.self.equal?(after.history) && %i[select each each_with_object].include?(ev.method_id)
  end
  bounded = meter.enable { probe.send(:poker_public_ranges, after) }
  assert(bounded == fields && bounded[:profiles].values.sum { |profile| profile[:observations] } >= 5,
    'Reading only current bet prices lost public opponent learning')
  assert(full_scans.zero?, 'One bot decision scanned every older hand for the current bet')
  probe.applied_rows = 0
  assert(after == probe.replay(session, full, repo) && probe.applied_rows.zero?, 'Unchanged projection reapplied a deal')
  different = full.last.merge('value'=>'wrong')
  older = full.first.dup
  forged = older.merge('__insertion_user'=>'another account')
  assert(GameRoomSnapshot.includes_event?(full, older) && !GameRoomSnapshot.includes_event?(full, forged),
    'Indexed lookup accepted the wrong content or rejected a copy of an earlier accepted event')
  unordered = GameRoomSnapshot::EventLog.from_owned([full.last.dup, older.dup])
  assert(!unordered.indexed && GameRoomSnapshot.includes_event?(unordered, full.last.dup) &&
    !GameRoomSnapshot.includes_event?(unordered, forged), 'Unordered log changed full-row membership')
  assert(probe.event_sound_cues(event:different, before_replay:previous, after_replay:after,
    history:[], viewer:'A', random_variant:nil).nil?, 'A different move borrowing an accepted ID produced a cue')
  corrected = GameRoomSnapshot::EventLog.from_owned([rows.first.merge('__insertion_user'=>'B')] + rows.drop(1))
  rebuilt = probe.replay(session, corrected, repo)
  assert(rebuilt == GameRoomGames::Poker.new.replay(session, Array.new(corrected), repo), 'An authority change reused old cards')
  assert(rebuilt.accepted_events != after.accepted_events, 'The fixture did not reject the changed original dealer')
end
# Real short-deck exhaustion was missed by plain Array/cold replay checks.
# Reproduce a full native log and an append to a sealed prefix; both must
# place one shuffle before the new exchange without touching older speech.
people = %w[A B C D]
trial = TimedCardCase.new(GameRoomGames::Poker.new,
  {'variant'=>'draw', 'deck'=>'nine', 'thinking_time'=>0, 'jacks_or_better'=>false}, people)
4.times do
  break if trial.replay.state[:phase] == :exchange
  trial.act(trial.game.legal_actions(trial.replay, trial.replay.current_player).find { |a| %w[call check].include?(a['action']) })
end
2.times do
  trial.act(trial.game.legal_actions(trial.replay, trial.replay.current_player).find { |a| JSON.parse(a.fetch('cards')).size == 3 })
end
rows = trial.events.map { |e| e.merge('__insertion_user'=>e.fetch('actor')) }
session = trial.session.merge('__players'=>people, 'table_id'=>314, 'player_one'=>'A')
prefix = GameRoomSnapshot::EventLog.from_owned(rows[0...-1])
all = GameRoomSnapshot::EventLog.append_owned(prefix, rows.last(1))
expected = trial.game.replay(session, rows, repo)
id = repo.event_id(rows.last)
assert(expected.history.select { |line| line.event_id == id }.map(&:kind).first(2) == [:reshuffle, :game],
  'Fixture failed to exhaust the stock or produced the wrong order')
warm = CountedCardPoker.new
before = warm.replay(session, prefix, repo)
unchanged = before.history.map(&:key)
warm.applied_rows = 0
assert(warm.replay(session, all, repo) == expected && warm.applied_rows == 1, 'Cached reshuffle differs or reread old moves')
assert(before.history.map(&:key) == unchanged && before.history.none? { |line| line.kind == :reshuffle }, 'Rewrote a prior snapshot')
assert(CountedCardPoker.new.replay(session, all, repo) == expected, 'Native cold replay cannot reconstruct the same shuffle')
puts 'PASS Poker ordinary timed/untimed Holdem and draw: original rows, timeout, append, repeated read, changed dealer and rejected sound'
