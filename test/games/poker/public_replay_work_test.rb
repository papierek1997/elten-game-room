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
puts 'PASS Poker ordinary timed/untimed Holdem and draw: original rows, timeout, append, repeated read, changed dealer and rejected sound'
