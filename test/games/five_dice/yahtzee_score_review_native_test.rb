require_relative '../../support/typing_native_form'
require_relative '../../support/cat_head_tail'
require_relative '../../../games/yahtzee'

NativeOptionTest.language = 'en'
class YahtzeeReviewDriver < NativeTypingFormDriver
  # Opening a player's sheet intentionally changes the active nested form.
  def key(code)
    @form = @fiber.resume([[code], ''])
    @form = @fiber.resume([[], '']) if @fiber.alive?
  end
end

game = GameRoomGames::Yahtzee.new
players = %w[Alice Carol Bob]
repo = CatHeadTailRepository.new(players)
events = []
GameRoomGames::Yahtzee::STANDARD_CATEGORIES.each do |category|
  players.each do |player|
    events << cht_event(events.size + 1, player, 'roll', '1,2,3,4,5')
    events << cht_event(events.size + 1, player, 'score', category)
  end
end
[true, false].each do |bonus|
  opts = game.default_options.merge('upper_bonus'=>bonus, 'extra_categories'=>false, 'matches'=>2)
  replay = game.replay({'options'=>JSON.generate(opts)}, events, repo)
  assert(replay.state[:match] == 2 && replay.accepted_events == events, 'Second sheet was not reached')
  [['Alice', [], 'Alice'], ['Alice', [:shift], 'Carol'], ['Observer', [:shift], 'Alice']].each do |viewer, modifiers, target|
    shortcut = game.custom_game_shortcuts(replay, viewer).find { |c| c.key == 'v' && c.modifiers == modifiers }
    program = NativeOptionTest::Program.new
    screen = GameScreen.allocate
    screen.instance_variable_set(:@program, program)
    NativeOptionUI.speak('reset') unless NativeOptionUI.spoken
    NativeOptionUI.spoken.clear
    driver = YahtzeeReviewDriver.new(program: program) { screen.send(:browse_shortcut_choices, shortcut) }
    unless modifiers.empty?
      assert(driver.form.fields.first.options.first == target, 'Opponents chooser starts on the wrong person')
      NativeOptionUI.spoken.clear
      driver.key(13)
    end
    list = driver.form.fields.first
    title = "#{target}'s score sheet, match 2"
    assert(list.header == title && NativeOptionUI.spoken.join(' ').scan(title).one?, 'Sheet heading was missed or repeated')
    assert(list.options.first.start_with?('Ones:') && !list.options.include?(title), 'First category displaced by a heading')
    assert(list.options.any? { |s| s.start_with?('Ones through Sixes:') && s.include?('63') } == bonus,
      'School target must only appear with the bonus on')
    driver.key(27)
    driver.key(27) unless modifiers.empty?
  end
end
puts 'PASS native own/opponent/observer sheets: one heading, first category, second game, optional school target'
