require_relative '../../support/typing_native_form'
require EltenTestHost.file('src/ui/controls/table_box.rb')
require EltenTestHost.file('src/eapi/tasks.rb')
require_relative '../../../lib/mania_pisania/survival_rankings_screen'

NativeOptionTest.language = 'en'
program = NativeOptionTest::Program.new
store = Object.new
store.define_singleton_method(:available_to?) { true }
store.define_singleton_method(:ranking) do |difficulty, token:|
  NativeOptionTest.assert(difficulty == 'medium' && token, 'Selected difficulty did not reach the rankings')
  [%w[1 Alice 22], %w[2 Bob 21]]
end
# The companion integration test exercises real Tasks and the server contract.
# Run this UI fixture synchronously so its driver owns each keyboard frame.
EltenAPI::Tasks.define_singleton_method(:run) do |**_options, &operation|
  operation.call(nil, EltenAPI::Tasks::CancellationToken.new)
end
screen = GameRoomTyping::SurvivalRankingsScreen.new(program, server_tables: nil, store: store)

chosen = nil
picker = NativeTypingFormDriver.new(program: program) do
  chosen = screen.send(:choose, %w[Easy Medium Hard], 0)
end
NativeOptionTest.assert(picker.form.fields.first.header == 'Survival leaderboards', 'The native chooser lacks its heading')
picker.press([40])
NativeOptionTest.assert(NativeOptionUI.spoken.any? { |line| line.include?('Medium') }, 'The medium difficulty was not announced')
picker.press([13])
picker.finished
NativeOptionTest.assert(chosen == 1, 'Enter did not choose the announced difficulty')

view = NativeTypingFormDriver.new(program: program) { screen.send(:show_ranking, 'medium', 'Medium') }
table = view.form.fields.first
NativeOptionTest.assert(table.is_a?(TableBox) && table.columns == ['Place', 'Player', 'Correct words'], 'The native table lacks its word-count column')
NativeOptionTest.assert(table.header == 'Medium: Survival leaderboards' && table.rows.first == %w[1 Alice 22],
  'The ranking opened with the wrong heading or result')
view.press([40])
NativeOptionTest.assert(table.index == 1 && NativeOptionUI.spoken.any? { |line| line.include?('Bob') },
  'The second ranked player was not announced on Down')
view.press([27])
view.finished

scope = true
store.define_singleton_method(:available_to?) { scope }
store.define_singleton_method(:ranking) { |*, **| [%w[1 Alice 22], %w[2 Bob 21]] }
late = NativeTypingFormDriver.new(program: program) { screen.send(:show_ranking, 'medium', 'Medium') }
NativeOptionTest.assert(late.form.fields.first.is_a?(TableBox), 'Leaderboard not shown before session change')
scope = false
NativeOptionUI.spoken.clear
late.press([40])
NativeOptionTest.assert(!late.form.game_room_hotkeys_active? && late.form.fields.first.index == 0 &&
  NativeOptionUI.spoken.none? { |line| line.include?('Bob') } && !EltenAPI::KeyboardState.current.pressed.any?,
  'A revoked ranking announced the next player or passed Down to its caller')
# Unlike an ordinary submit, revocation exits without a nested host tick.
# Releasing the physical key belongs to the next frame, not to the form.
late.tick(late.form)
late.finished

puts 'PASS Survival rankings native controls: difficulty, Enter, ranked player speech and Escape'
