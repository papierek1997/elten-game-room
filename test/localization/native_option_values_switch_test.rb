require_relative '../support/game_option_editor_native'

# Opening a new form after a language change must not reuse values that were
# translated when the game class was loaded. Keep the same game instances.
options = {'biblios'=>'penalty','makao'=>'profile','mancala'=>'variant','monopoly'=>'board','poker'=>'variant',
  'rummy'=>'discard_mode','battleship'=>'fleet','uno'=>'deck','duck_racing'=>'question_language'}
games = options.keys.to_h { |id| [id, EltenGameRoom::GAME_REGISTRY.build(id)] }
read = ->(id,key) do
  ui = NativeOptionTest::Driver.new(games.fetch(id), creating_table: true)
  control = ui.control(key)
  raise "Option not accessible: #{id}/#{key}" unless ui.visible?(control) && control.is_a?(ListBox)
  labels = control.options.to_a.dup
  ui.press([27])
  ui.finished
  raise 'Browsing the choices wrote settings' unless ui.program.writes.empty?
  labels
end
NativeOptionTest.language = 'en'
english = options.to_h { |id,key| [id,read.call(id,key)] }
NativeOptionTest.language = 'pl'
options.each do |id,key|
  labels = read.call(id,key)
  raise "Stale choices in #{id}/#{key}" if labels == english.fetch(id) || labels.size != english.fetch(id).size
end
NativeOptionTest.language = 'en'
options.each { |id,key| raise "Did not return to English in #{id}" unless read.call(id,key) == english.fetch(id) }
puts 'PASS nine native setup lists change language and return to English without recreating the game'
