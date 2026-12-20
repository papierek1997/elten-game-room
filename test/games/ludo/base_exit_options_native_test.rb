require_relative '../../support/game_option_editor_native'

# New tables of both Ludo games cannot choose base exit on any roll. Tables
# recorded with it can still be opened and returned to the usual rule.
def finish_editor(driver)
  driver.focus(driver.form.accept_button)
  driver.press([13])
  result = driver.finished
  result.fetch(:game_options, result) # editing returns the options themselves
end

{
  'en' => ['Rolls that let a pawn leave its base', ['1 or 6', 'only 6']],
  'pl' => ['Rzut pozwalający wyjść z bazy', ['jedynka lub szóstka', 'tylko szóstka']]
}.each do |language, (header, choices)|
  NativeOptionTest.language = language
  gates = GameRoomGames::LudoTwoGates.new
  %w[one_or_six six].each_with_index do |expected, index|
    driver = NativeOptionTest::Driver.new(gates, creating_table: true)
    field = driver.focus('base_exit')
    NativeOptionTest.assert(field.header == header && field.options == choices, "#{language}: wrong base-exit list: #{[field.header, field.options].inspect}")
    NativeOptionTest.assert(field.index == 0, "#{language}: wrong default base exit")
    driver.press([40]) if index == 1
    NativeOptionTest.assert(field.index == index, "#{language}: wrong base-exit index after one step")
    NativeOptionTest.assert(finish_editor(driver)['base_exit'] == expected, "#{language}: #{expected} was not saved")
  end
end

NativeOptionTest.language = 'en'
gates = GameRoomGames::LudoTwoGates.new
driver = NativeOptionTest::Driver.new(gates, initial_options: gates.default_options.merge('base_exit' => 'any'))
NativeOptionTest.assert(driver.control('base_exit').index == 0, 'An older any-roll table does not offer the usual rule')
NativeOptionTest.assert(finish_editor(driver)['base_exit'] == 'one_or_six', 'An edited any-roll table kept the removed rule')

classic = GameRoomGames::Ludo.new
label = classic.effective_option_definitions.find { |entry| entry.key == 'enter_on_six' }.label
labels = ->(editor) { editor.form.fields.grep(CheckBox).map(&:label) }
driver = NativeOptionTest::Driver.new(classic, creating_table: true)
NativeOptionTest.assert(!labels.call(driver).include?(label), 'A new classic table can turn off leaving on a six')
driver.toggle('enter_on_one')
saved = finish_editor(driver)
NativeOptionTest.assert(saved['enter_on_six'] == true && saved['enter_on_one'] == false, "The hidden setting was lost: #{saved.inspect}")
driver = NativeOptionTest::Driver.new(classic, initial_options: classic.default_options.merge('enter_on_six' => false))
NativeOptionTest.assert(labels.call(driver).include?(label), 'An older any-roll table cannot restore the usual rule')
driver.toggle('enter_on_six')
NativeOptionTest.assert(finish_editor(driver)['enter_on_six'] == true, 'The usual rule was not restored')
puts 'PASS Ludo base exit: native creation in English and Polish, older tables and saved options'
