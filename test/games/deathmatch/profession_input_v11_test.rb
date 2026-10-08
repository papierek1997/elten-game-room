require_relative '../../support/deathmatch_keyboard'
require_relative '../../../lib/deathmatch/profession_spec'

helper = DeathmatchTurnSpeedCase.new
choices = []
spec = GameRoomDeathmatch::ProfessionSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false,
  professions: [nil, 'soldier'], profession_entries: [0, 0])
surface = GameSurfaces::DeathmatchSurface.new(spec)
surface.on_deathmatch_command = ->(action, value) { choices << [action, value]; true }
list = surface.fields.first
assert(list.is_a?(ListBox) && list.index == 0, 'Missing native list or Soldier default')
assert(list.options.length == 4 && list.options.all? { |text| text.include?('.') }, 'Choice descriptions missing')
chat = EditBox.new('Chat', text: 'Unchanged draft', quiet: true)
form = GameRoomUI::Form.new([list, chat], quiet: true)
form.game_room_background_help_enabled = true
form.focus
helper.driver.frame(form, helper.tap(0x28))
assert(list.index == 1 && choices.empty?, 'Arrow selected instead of highlighting Berserker')
changed_other = GameRoomDeathmatch::ProfessionSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false,
  professions: [nil, 'mercenary'], profession_entries: [0, 0])
assert(surface.reusable_for?(changed_other), 'Another player choice rebuilt the local pending list')
surface.update_spec(changed_other)
assert(surface.fields.first.equal?(list) && list.index == 1, 'Another choice lost local highlight')
assert(SpeechOutput.calls.any? { |call| call[0].include?('Berserker. Stronger at low health') }, 'Native focus did not speak the description')
helper.driver.frame(form, helper.tap(0x09))
assert(form.index == 1 && choices.empty?, 'Tab/blur silently confirmed Soldier')
helper.driver.frame(form)
helper.driver.frame(form, helper.press(0x09, [0x10, 0xA0]), held: [0x10, 0xA0, 0x09])
helper.driver.frame(form, [[0x09, false], [0xA0, false]])
assert(form.index == 0 && list.index == 1 && choices.empty?, 'Returning focus lost the pending selection')
helper.driver.frame(form, helper.tap(0x0D))
assert(choices == [['profession', 'berserker']], 'Enter did not confirm the highlighted profession')
helper.driver.frame(form, helper.tap(0x0D))
assert(choices.length == 1, 'Enter duplicated an in-flight choice')
assert(!surface.input_active?(form), 'Pending player controls are active before acceptance')

surface = GameSurfaces::DeathmatchSurface.new(spec)
surface.on_deathmatch_command = ->(action, value) { choices << [action, value]; true }
list = surface.fields.first
form = GameRoomUI::Form.new([list, chat], quiet: true)
form.game_room_background_help_enabled = true
cancelled = false
form.cancel_button = Button.new('Leave')
form.cancel_button.on(:press) { cancelled = true }
form.focus
helper.driver.frame(form, helper.tap(0x28))
helper.driver.frame(form, helper.tap(0x1B))
assert(choices.last == ['profession', 'soldier'] && !cancelled, 'Escape did not choose Soldier or escaped the game')

%w[soldier berserker partisan mercenary].each do |id|
  selected = GameRoomDeathmatch::ProfessionSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false,
    professions: [id, 'soldier'], profession_entries: [0, 0])
  view = GameSurfaces::DeathmatchSurface.new(selected)
  view.apply_preferences(nil)
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  engine.configure_professions([id, 'soldier'])
  view.present(engine.snapshot, '')
  tips = view.fields.first.get_tips.join(' ')
  assert(tips.include?('Charge forward') == (id == 'berserker'), 'Charge help leaks between professions')
  assert(tips.include?('Dodge left') == (id == 'partisan'), 'Dodge help leaks between professions')
  view.handle_command('health')
  assert(SpeechOutput.calls.last[0].include?("out of #{id == 'mercenary' ? 125 : 100}"), 'H omitted profession maximum')
  view.handle_command('scores')
  assert(SpeechOutput.calls.last[0].include?(id.capitalize), 'Shift+S omitted profession')
  if id == 'partisan'
    assert(tips.include?('Bow') && tips.include?('Sniper rifle') && !tips.include?('MK-14'), 'Help uses old slot labels')
    engine.configure_professions([id, 'partisan'])
    engine.send(:apply_poison, 1, 0)
    view.present(engine.snapshot, '')
    assert(SpeechOutput.calls.last[0] == 'You are poisoned.', 'Victim did not hear poison onset')
    count = SpeechOutput.calls.length
    view.present(engine.snapshot, '')
    assert(SpeechOutput.calls.length == count, 'Unchanged poison was announced again')
    view.present(engine.snapshot.reject { |key, _| key == 'c' }, '')
    assert(SpeechOutput.calls.length == count, 'Missing auxiliary combat state announced a false cure')
    view.present(engine.snapshot, '')
    assert(SpeechOutput.calls.length == count, 'Restored auxiliary combat state repeated the onset')
    view.handle_command('health')
    assert(SpeechOutput.calls.last[0].include?('Poisoned.'), 'H omitted active poison')
    engine.send(:clear_poison, 0, 'poison_cure')
    view.present(engine.snapshot, '')
    assert(SpeechOutput.calls.last[0] == 'The poison has ended.', 'Victim did not hear cure')
    engine.send(:apply_poison, 1, 0)
    view.present(engine.snapshot, '')
    60.times { engine.step(1) }
    view.present(engine.snapshot, '')
    assert(SpeechOutput.calls.last[0] == 'The poison has ended.', 'Victim did not hear expiry')
  end
  next unless id == 'berserker'
  view.apply_preferences('keys' => {'ability_left' => [0x54]})
  current_form = GameRoomUI::Form.new(view.fields, quiet: true)
  current_form.focus
  helper.driver.frame(current_form)
  helper.driver.frame(current_form, helper.tap(0x54))
  assert(view.input(current_form)[:commands].empty?, 'Charge with firearm was sent')
  assert(SpeechOutput.calls.last[0].include?('Select Fists or Knife'), 'Wrong-weapon reason was not spoken')
  engine.command(0, 'weapon_select_4')
  view.present(engine.snapshot, '')
  helper.driver.frame(current_form)
  helper.driver.frame(current_form, helper.tap(0x54))
  assert(view.input(current_form)[:commands] == ['ability_left'], 'Rebound ability did not traverse native keyboard')
  engine.command(0, 'ability_left')
  view.present(engine.snapshot, '')
  helper.driver.frame(current_form)
  helper.driver.frame(current_form, helper.tap(0x54))
  assert(view.input(current_form)[:commands].empty?, 'Cooldown ability was sent')
  assert(SpeechOutput.calls.last[0].include?('not ready yet'), 'Cooldown reason was not spoken')
end
puts 'PASS native ListBox arrows, Enter, Escape, Tab/chat blur, focus return, pending controls, profession help and H/Shift+S'
