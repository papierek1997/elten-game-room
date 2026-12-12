require_relative '../../support/duck_challenge_native'
require_relative '../../support/cat_head_tail'
require_relative '../../../games/kosciane'
require_relative '../../../games/balut'
require_relative '../../../games/dice_poker'

GameRoomLocalization.boot(settings: {'interface_language'=>'en'}, host_language: 'en')
players = %w[Alice Bob]
repository = CatHeadTailRepository.new(players)
driver = DuckChallengeNativeDriver.new
[GameRoomGames::Yahtzee.new, GameRoomGames::Balut.new, GameRoomGames::Kosciane.new,
 GameRoomGames::DicePoker.new].each do |game|
  session = {'options'=>JSON.generate(game.new_game_options({}))}
  poker = game.id == 'dice_poker'
  events = poker ? [cht_event(1, 'Alice', 'ante', '1')] : []
  surface = -> { GameSurfaces.build(game.surface_spec(game.replay(session, events, repository), 'Alice')) }
  label = ->(control) {control.fields.first.options.first}
  assert(label.call(surface.call) == 'Roll the dice', "Initial action for #{game.id}")
  events << cht_event(events.length+1, 'Alice', 'roll', '1,2,3,4,5')
  control = surface.call
  prompt = poker ? 'Keep this hand' : 'Record the score'
  assert(label.call(control) == prompt, "#{game.id}: wrong Enter label without selected dice")
  control.handle_command('select_die', 'value'=>2)
  assert(label.call(control) == 'Roll the dice', "#{game.id}: wrong action after selection")
  control.handle_command('unselect_die', 'value'=>2)
  assert(label.call(control) == prompt, "#{game.id}: label not restored")
  actions = []
  control.on_action { |action| actions << action.name }
  form = driver.form(control)
  driver.frame(form, driver.tap(0x0d))
  if %w[kosciane balut].include?(game.id)
    assert(actions == ['open_score_grid'], 'Did not open score grid')
  else
    assert(actions.empty? && control.cancel_pending_action?, "Unexpected roll in #{game.id}")
    assert(control.fields.first.header == (poker ? prompt : 'Choose a scoring category'), 'Wrong prompt')
    control.cancel_pending_action!
    assert(label.call(control) == prompt, "Escape did not restore #{game.id} action")
  end
  next unless game.id == 'yahtzee'
  2.times {events << cht_event(events.size+1, 'Alice', 'roll', '1,2,3,4,5')}
  control = surface.call
  assert(control.cancel_pending_action!, 'Third roll did not open the list')
  assert(label.call(control) == prompt, 'Escape after third roll promises another roll')
end
puts 'PASS four dice surfaces: label follows actual Enter, deselection and Escape'
