require_relative '../../support/game_option_editor_native'
require_relative '../../../lib/mania_pisania/client'
require_relative '../../../lib/saved_game_archive'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

mod = GameRoomTyping::SharedText
game = GameRoomGames::ManiaPisania.new
plain = game.class.new
repo = GameRoomSavedGameArchive::ReplayRepository.new
def repo.replay_authentication_identity; :native_log; end
item = {'text'=>('Krótkie słowo. '*1200).strip, 'title'=>'Example'}
opt = game.normalize_options({'variant'=>'free','text'=>'pasted'}.merge(
  GameRoomTyping::TextSelection.describe("local:#{'0'*64}", item)))
session = {'__players'=>%w[Alice Bob], '__table_owner'=>'Alice', 'options'=>JSON.generate(opt)}
actions = mod.fitted_parts(item['text'],max_parts:100,title:item['title']) { true }.map { |part| mod.action_data(0,part) }
actions << {'action'=>'start','round'=>0,'seed'=>9}
actions << {'action'=>'save_begin','round'=>1,'save_id'=>'a'*32}
events = GameRoomSnapshot::EventLog.from_owned([])
compare = lambda do |log, ctx|
  expected = plain.replay(ctx,log.to_a,repo)
  actual = game.replay(ctx,log,repo)
  assert_equal(expected.state,actual.state)
  assert_equal(expected.history,actual.history)
  assert_equal(expected.accepted_events,actual.accepted_events)
  assert_equal(expected.round_timing,actual.round_timing)
  actual
end
actions.each do |action|
  rows = GameRoomActionPayload.commands(game.id,action).map.with_index do |cmd,i|
    {'id'=>events.size+i+1,'action'=>cmd.action,'actor'=>'Alice','value'=>cmd.value,
      '__insertion_user'=>'Alice','__authority_user'=>'Alice'}
  end
  rows.each do |row|
    events = GameRoomSnapshot::EventLog.append_owned(events,[row])
    compare.call(events,session)
  end
end
result = compare.call(events,session)
assert(result.state[:saving], 'Save did not start')
result.state.clear
calls = 0
trace = TracePoint.new(:call) { |event| calls += 1 if event.method_id == :apply && event.self.equal?(game) }
trace.enable { compare.call(events,session) }
assert_equal(0, calls)
compare.call(events,session.merge('__table_owner'=>'Bob'))
changed = events.to_a
changed[0] = changed[0].merge('__insertion_user'=>'Bob')
altered = GameRoomSnapshot::EventLog.from_owned(changed)
assert(!compare.call(altered,session).state[:shared_text], 'Old text authorized after changing its first sender')
compare.call(events,session)
puts 'PASS Typing: append-only and cold projection agree at every fragment, including handover and replaced input'
