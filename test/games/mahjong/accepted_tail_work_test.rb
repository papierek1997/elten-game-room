require_relative '../../support/assertions'
require_relative '../../support/snapshot_work'
require_relative '../../support/mahjong_table_game'
require_relative '../../../games/mahjong'
require_relative '../../../lib/game_sounds'
include GameRoomTest::Assertions
include MahjongTableGameTest

repo = Class.new(MahjongTableGameTest::Repository) do
  attr_accessor :reads
  def event_id(row); @reads = @reads.to_i + 1; super; end
end.new
row_class = Class.new(Hash) do
  def ==(other); self.class.comparisons += 1; super; end
  class << self; attr_accessor :comparisons; end
end
game = GameRoomGames::Mahjong.new
context = GameRoomGames::ActionContext.new(session_id:45,random_source:MahjongTableGameTest::RandomSource.new)
opts = game.normalize_options('variant'=>'hong_kong','hong_kong_winds'=>'4')
session = {'id'=>45,'players'=>%w[Alice Bob Carol Dave],'options'=>JSON.generate(opts)}
rows = []
view = game.replay(session,[],repo)
96.times do |index|
  actor = game.active_actors(view).first
  choice = game.automatic_action(view,actor,context:context) || game.table_bot_selection(view,actor)
  status, plan = game.action_for(choice,view,actor,context:context)
  assert_equal(:ok,status)
  # Include a previously unused lower ID and retain increasing gaps.
  number = index == 60 ? 17 : (index + 1) * 2
  event = row_class.new.merge!(table_event(number,plan.events.first,actor:actor))
  previous = view
  repo.reads = 0
  view = game.incremental_replay(previous,session,[event],repo)
  assert_equal(previous.accepted_events.length + 1,view.accepted_events.length)
  if [55,92].include?(index)
    assert(repo.reads <= 3,"Appending one new ID inspected #{repo.reads} old IDs")
    row_class.comparisons = 0
    game.event_sound_cues(event:event,before_replay:previous,after_replay:view,history:[],viewer:actor,random_variant:nil)
    assert(row_class.comparisons <= 4,"Sound routing compared #{row_class.comparisons} old rows")
  end
  if index == 55 # Before the deliberate out-of-order correction.
    # This is the presenter's real fallback, without passing a pre-sliced
    # history. Count the actual HistoryEntry reader, not just comparisons
    # of the low-level wire rows in the Mahjong cue selector.
    reads = 0
    probe = TracePoint.new(:c_call,:call) do |call|
      reads += 1 if call.method_id == :event_id && call.self.is_a?(GameRoomGames::HistoryEntry)
    end
    previous_history = previous.history.map(&:text)
    cue = probe.enable { GameRoomSounds.event_cue(game:game,event:event,before_replay:previous,
      after_replay:view,repository:repo,viewer:actor) }
    assert(view.history.is_a?(GameRoomSnapshot::HistoryLog) && view.history.frozen? && view.history.ordered,
      'An ordinary incremental Mahjong turn discarded its ordered history')
    assert(reads < 12,"The public cue looked through #{reads} older history lines")
    expected_history = view.history.select { |line| line.event_id == event['id'] }
    assert_equal(GameRoomSounds.event_cue(game:game,event:event,before_replay:previous,
      after_replay:view,repository:repo,viewer:actor,history:expected_history),cue)
    assert_equal(previous_history,previous.history.map(&:text))
  end
  rows << event
  if index == 65
    # Reuse an accepted ID for a different, otherwise legal current action.
    actor = game.active_actors(view).first
    choice = game.automatic_action(view,actor,context:context) || game.table_bot_selection(view,actor)
    _, plan = game.action_for(choice,view,actor,context:context)
    reused = table_event(17,plan.events.first,actor:actor)
    ignored = game.incremental_replay(view,session,[reused],repo)
    assert_equal(view.accepted_events,ignored.accepted_events)
    assert_equal(nil,game.event_sound_cues(event:reused,before_replay:view,after_replay:ignored,history:[],viewer:actor,random_variant:nil))
    rows << reused
  end
end
cold = GameRoomGames::Mahjong.new.replay(session,rows.map(&:to_h),repo)
assert_equal(view.accepted_events,cold.accepted_events)
assert_equal(view.history.map(&:text),cold.history.map(&:text))
assert_equal(round_snapshot(view.state[:round]),round_snapshot(cold.state[:round]))
# A regular live refresh uses replay, not the bot simulation's incremental
# entry point above. Its accepted transcript should stay the native log
# when every event was accepted; a rejected row must not be included.
def repo.replay_authentication_identity; :mahjong_native_tail; end
native_game = GameRoomGames::Mahjong.new
prefix = GameRoomSnapshot::EventLog.from_owned(rows.take(55).map(&:to_h))
prior = native_game.replay(session, prefix, repo)
whole = GameRoomSnapshot::EventLog.append_owned(prefix, [rows.fetch(55).to_h])
later = GameRoomTest::SnapshotWork.without_prefix_walk { native_game.replay(session, whole, repo) }
assert(later.accepted_events.equal?(whole), 'An all-accepted native transcript was rebuilt')
assert_equal(prior.history.size + 1, later.history.size)
bad = rows.fetch(56).to_h.merge('actor'=>'Observer')
rejected = native_game.replay(session, GameRoomSnapshot::EventLog.append_owned(whole, [bad]), repo)
assert_equal(whole, rejected.accepted_events)
assert_equal(later.history, rejected.history)
puts 'PASS single Mahjong append and cue: bounded historical ID/equality reads, lower unused ID, duplicate, cold replay'
