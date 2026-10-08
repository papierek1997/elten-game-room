require_relative '../../support/deathmatch_keyboard'
require_relative '../../../lib/deathmatch/profession_spec'
require File.join(EltenTestHost.root, 'src/ui/controls/grid_box')
GridBox = EltenAPI::Controls::GridBox unless defined?(GridBox)
require_relative '../../../lib/game_surfaces'

helper = DeathmatchTurnSpeedCase.new
choices = []
make_spec = ->(profession, entry, round) do
  GameRoomDeathmatch::ProfessionSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false,
    professions: [profession, 'soldier'], profession_entries: [entry, 0], round: round)
end
layout = GameRoomLayout::Screen.new(view_spec: GameRoomLayout::ViewSpec.new(surface: make_spec.call(nil, 0, 1)),
  chat_text: 'Unchanged draft', focus_location: [:game, 0])
form = layout.form
form.game_room_background_help_enabled = true
form.focus
[[0x0D, 'berserker', 0, 1], [0x1B, 'soldier', 1, 1], [0x0D, 'berserker', 1, 2]].each do |key, profession, entry, round|
  pending = make_spec.call(nil, entry, round)
  layout.update(view_spec: GameRoomLayout::ViewSpec.new(surface: pending), history_items: [], user_items: [], users_header: '')
  form.focus
  list = layout.surface.fields.first
  assert(list.is_a?(GameRoomDeathmatch::ProfessionList), 'Real profession list is missing')
  layout.surface.on_deathmatch_command = ->(action, value) { choices << [action, value]; true }
  helper.driver.frame(form, helper.tap(0x28))
  helper.driver.frame(form, helper.tap(key))
  assert(choices.last == ['profession', profession], 'Native Enter/Escape chose the wrong profession')
  selected = make_spec.call(profession, entry, round)
  layout.update(view_spec: GameRoomLayout::ViewSpec.new(surface: selected), history_items: [], user_items: [], users_header: '')
  field = layout.surface.fields.first
  assert(field.is_a?(GameSurfaces::DeathmatchField), 'Accepted profession left the old chooser in the layout')
  assert(form.fields[form.index].equal?(field), 'Accepted profession did not select the game field')
  assert(SpeechOutput.calls.last[0].include?('Arena'), "Accepted profession did not focus the replacement game field: #{key}, #{$activecontrols.map(&:class)}, #{SpeechOutput.calls.last.inspect}")
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  engine.configure_professions([profession, 'soldier'])
  layout.surface.present(engine.snapshot, '')
  helper.driver.frame(form, helper.press(0x57), held: [0x57])
  assert(layout.surface.input(form)[:forward] == 1, 'W after choosing a profession does not move')
  helper.driver.frame(form)
  assert(layout.chat.text == 'Unchanged draft', 'Profession transition changed the chat draft')
end
puts 'PASS native profession Enter/Escape, rejoin and round replacement focus, immediate W input and chat draft'

pending = make_spec.call(nil, 2, 3)
accepted = make_spec.call('soldier', 2, 3)
assert(pending != accepted && !pending.eql?(accepted), 'Struct equality ignores profession metadata')
assert(accepted.eql?(make_spec.call('soldier', 2, 3)), 'Equal profession specifications differ')
assert(accepted.hash == make_spec.call('soldier', 2, 3).hash, 'Equal profession specs have different hashes')
assert(accepted != make_spec.call('soldier', 3, 3), 'Struct equality ignores entry generation')
layout.update(view_spec: GameRoomLayout::ViewSpec.new(surface: pending), history_items: [], user_items: [], users_header: '')
list = layout.surface.fields.first
form.focus
helper.driver.frame(form, helper.tap(0x28))
other = make_spec.call(nil, 2, 3)
other.professions[1] = 'partisan'
layout.update(view_spec: GameRoomLayout::ViewSpec.new(surface: other), history_items: [], user_items: [], users_header: '')
assert(layout.surface.fields.first.equal?(list) && list.index == 1, 'Remote profession changed local highlight')
form.index = form.fields.index(layout.chat)
form.focus
helper.driver.frame(form)
layout.chat.index, layout.chat.check = 2, 5
spoken = SpeechOutput.calls.length
layout.update(view_spec: GameRoomLayout::ViewSpec.new(surface: accepted), history_items: [], user_items: [], users_header: '')
assert(form.fields[form.index].equal?(layout.chat), 'Accepted profession stole chat focus')
assert(SpeechOutput.calls.length == spoken && [layout.chat.index, layout.chat.check] == [2, 5], 'Chat selection/speech changed')
form.index = form.fields.index(layout.surface.fields.first)
$activecontrols = []
layout.update(view_spec: GameRoomLayout::ViewSpec.new(surface: pending), history_items: [], user_items: [], users_header: '')
assert(SpeechOutput.calls.length == spoken, 'Hidden form replacement spoke or stole focus')
puts 'PASS profession spec equality/generation, remote choice preservation, chat selection and offscreen refresh'
