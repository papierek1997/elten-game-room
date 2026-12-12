require_relative '../../support/game_option_editor_native'
require_relative '../../../lib/mania_pisania/client'

saved = {}
NativeOptionTest::Program.prepend(Module.new do
  define_method(:read_json) { |path, default:| Marshal.load(Marshal.dump(saved.fetch(path, default))) }
  define_method(:update_json) do |path, default:, &block|
    data = read_json(path, default: default)
    block.call(data)
    saved[path] = data
  end
end)
game = GameRoomGames::ManiaPisania.new
NativeOptionTest.language = 'en'
library = GameRoomTyping::TextLibrary.new(NativeOptionTest::Program.new)
source = library.import_text("An\u00a0orchard in blossom.", title: 'The orchard')
library.import_text('A separate book.', title: 'Unselected English text')
library.save_progress(source, 'position' => 1)
descriptor = GameRoomTyping::TextSelection.describe(source, library.fetch(source))
initial = game.normalize_options({'variant'=>'free', 'text'=>'local'}.merge(descriptor))
document_builds = 0
probe = TracePoint.new(:call) do |ev|
  document_builds += 1 if ev.defined_class == GameRoomTyping::Document && ev.method_id == :initialize
end
driver = probe.enable { NativeOptionTest::Driver.new(game, initial_options: game.normalize_options('variant'=>'memory')) }
NativeOptionTest.assert(document_builds.zero?, 'The memory variant parsed unrelated books to list their titles')
driver.focus(driver.form.cancel_button); driver.press([13]); driver.finished
2.times do
  entries = probe.enable { library.entries }
  NativeOptionTest.assert(entries.find { |row| row['id'] == source }['progress'] == 25.0, 'Word normalization changed the percentage')
end
NativeOptionTest.assert(document_builds <= 1, 'Unchanged library progress reparsed the books')
document_builds = 0
resolved = probe.enable { GameRoomTyping::TextSelection.resolve(initial, library) }
NativeOptionTest.assert(resolved['text'] == 'An orchard in blossom.' && document_builds.zero?, 'Checking a source constructed a full practice document')

options = game.table_creation_options({'variant'=>'free','text'=>'local','word_language'=>'en','input'=>'keyboard'}.merge(descriptor))
replay = GameRoomGames::Replay.new(state: {phase: :active, round: 1, seed: 1, options: options, results:{}}, players: ['Alice'])
[[0,0,'An orchard in blossom.'],[1,1,'orchard in blossom.'],[4,0,'An orchard in blossom.']].each do |saved_position,expected,sentence|
  library.save_progress(source, 'position'=>saved_position)
  client = GameRoomTyping::Client.new(NativeOptionTest::Program.new, game)
  client.bind_screen(session_id:1,table_id:15,owner:'Alice',viewer:'Alice',members:->{['Alice']})
  client.define_singleton_method(:covered?){false}
  client.define_singleton_method(:announce){|*,**|false}
  document_builds = 0
  probe.enable { 2.times { client.before_wait(replay,'Alice') } }
  engine = client.instance_variable_get(:@practice).engine
  NativeOptionTest.assert(document_builds == 1 && engine.position == expected && engine.remaining_sentence == sentence,
    'Starting, resuming or reopening a completed selection rebuilt the source or lost the reading position')
end

NativeOptionTest.language = 'pl'
[false, true].each do |switch|
  driver = NativeOptionTest::Driver.new(game, initial_options: initial)
  list = driver.form.fields.find { |c| c.respond_to?(:header) && c.header == GameRoomLocalization.translate('Local text') }
  NativeOptionTest.assert(driver.visible?(list) && list.options.fetch(list.index) == 'The orchard', 'The existing local text was silently replaced')
  NativeOptionTest.assert(!list.options.include?('Unselected English text'), 'Unrelated foreign text was exposed')
  if switch
    list.index = list.options.index { |title| title != 'The orchard' }
    list.trigger(:move)
  end
  minutes = driver.control('minutes'); minutes.index = 1; minutes.trigger(:move)
  driver.focus(driver.form.accept_button); driver.press([13])
  result = driver.finished
  NativeOptionTest.assert(result['minutes'] == 1 && (result['text_id'] == source) == !switch, 'Saving an unrelated change lost the selected source')
end
puts 'PASS local text: no unrelated book parsing; exact progress; an existing foreign-language import survives unrelated edits without exposing other imports'
