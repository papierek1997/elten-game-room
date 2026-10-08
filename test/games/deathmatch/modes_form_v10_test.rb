require_relative '../../support/game_option_form'
require_relative '../../../games/deathmatch'

game = GameRoomGames::Deathmatch.new
limits = {'deathmatch' => 'frag_limit', 'team' => 'team_frag_limit', 'lms' => 'round_limit'}
Form.driver = lambda do |form|
  definitions = game.effective_option_definitions
  controls = definitions.zip(form.fields.grep(ListBox)).to_h { |definition, control| [definition.key, control] }
  mode = controls.fetch('mode')
  form.index = form.fields.index(mode)
  %w[deathmatch team lms deathmatch].each do |value|
    mode.index = definitions.first.choices.index { |choice| choice.value == value }
    assert(mode.index, "Missing #{value} choice")
    mode.trigger(:move)
    assert(form.fields[form.index].equal?(mode), 'Mode change stole focus')
    visible = limits.values.reject { |key| form.hidden_controls.include?(controls.fetch(key)) }
    assert(visible == [limits.fetch(value)], "Mode #{value} exposes the wrong limit")
  end
  assert(controls.fetch('frag_limit').options.last == 'No limit, anyone can join a match in progress', 'Wrong unlimited label')
  controls.fetch('frag_limit').index = 4
  form.accept_button.trigger(:press)
end
editor = GameRoomOptionEditor.new(program: Object.new, defaults: ->(_game, _definitions) { game.default_options },
  remember: ->(*) {}, alert: ->(text) { raise text })
assert(editor.edit(game)['frag_limit'] == 0, 'Form did not save unlimited')
puts 'PASS v10 real option editor: dependent limits, immediate visibility, focus preservation and unlimited label'

limits.each do |mode, key|
  saved = game.normalize_options('mode' => mode, key => mode == 'deathmatch' ? 0 : 20)
  original = Marshal.dump(saved)
  Form.driver = lambda do |form|
    controls = game.effective_option_definitions.zip(form.fields.grep(ListBox)).to_h { |definition, control| [definition.key, control] }
    assert(controls.fetch('mode').index == limits.keys.index(mode), 'Reopened mode differs from the saved mode')
    assert(controls.fetch(key).options[controls.fetch(key).index] == (mode == 'deathmatch' ?
      'No limit, anyone can join a match in progress' : '20'), 'Reopened limit differs from the saved limit')
    controls.fetch('mode').index = (controls.fetch('mode').index + 1) % 3
    controls.fetch('mode').trigger(:move)
    form.cancel_button.trigger(:press)
  end
  assert(editor.edit(game, initial_options: saved).nil?, 'Cancelled mode edit returned changed options')
  assert(Marshal.dump(saved) == original, 'Cancelled edit mutated its initial options')
  Form.driver = ->(form) { form.accept_button.trigger(:press) }
  assert(editor.edit(game, initial_options: saved) == saved, 'Saving reopened options changed inactive or active limits')
  announcement = game.table_options_announcement(saved)
  visible = game.effective_option_definitions.select { |definition| game.option_visible?(definition, saved) }
  assert(visible.all? { |definition| announcement.include?(definition.label) }, 'Ctrl+R omits an active option')
  hidden = game.effective_option_definitions - visible
  assert(hidden.none? { |definition| announcement.split('. ').any? { |line| line.start_with?(definition.label + ':') } }, 'Ctrl+R reads inactive mode limits')
end
puts 'PASS mode options: cancel without mutation, reopen/save numeric values and Ctrl+R active-limit summary'
