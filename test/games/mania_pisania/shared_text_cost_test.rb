require_relative '../../support/game_option_editor_native'
require_relative '../../../lib/mania_pisania/client'
require_relative '../../../lib/saved_game_archive'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

mod = GameRoomTyping::SharedText
game = GameRoomGames::ManiaPisania.new
[2,3,4].each do |width|
  char = {2=>'ą',3=>'€',4=>'🙂'}.fetch(width)
  text = ('a' * (mod::CHUNK_BYTES - 1) + char) * 7
  expected = []
  text.each_char do |c|
    expected << +'' if expected.empty? || (expected.last.bytesize + c.bytesize) > mod::CHUNK_BYTES
    expected.last << c
  end
  assert_equal(expected, mod.split_text(text))
end
text = ('koniec. ważne! ' * 4000).strip
item = {'text'=>text, 'title'=>'Example'}
opts = game.normalize_options({'variant'=>'free', 'text'=>'pasted'}.merge(
  GameRoomTyping::TextSelection.describe("local:#{'0'*64}", item)))
session = {'__players'=>%w[Alice Bob], '__table_owner'=>'Alice', 'options'=>JSON.generate(opts)}
replay = game.replay(session, [], GameRoomSavedGameArchive::ReplayRepository.new)
parts = mod.fitted_parts(text, max_parts: 100, title:item['title']) { true }
builds = 0
trace = TracePoint.new(:call) { |event| builds += 1 if event.defined_class == GameRoomTyping::Document && event.method_id == :initialize }
trace.enable do
  parts.each do |part|
    prior = replay.state[:text_transfer]
    status, = game.action_for({'action'=>'text_part','part'=>part}, replay, 'Alice')
    assert_equal(:ok,status)
    assert_equal(part['index'],prior ? prior[:chunks].length : 0)
    assert_equal(nil,replay.state[:shared_text])
    assert(mod.apply(replay.state,part), 'valid text part rejected')
  end
end
assert_equal(text, replay.state[:shared_text]['text'])
assert_equal(0, builds)
bad = mod.fitted_parts('a🙂',max_parts:2,title:item['title']) { true }
assert(!mod.apply({options:{}},bad.first), 'Unsupported text accepted')
puts 'PASS Typing: UTF-8 transfer boundaries, validation without tokenization, immutable planning'
