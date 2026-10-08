require_relative '../../support/game_option_encoding'

def assert(value, message)
  raise message unless value
end

app = EltenGameRoom.allocate
app.define_singleton_method(:read_json) { |_path, default:| default }
app.define_singleton_method(:remember_multiple_choice_options) { |*_arguments| }
app.define_singleton_method(:alert) { |message| raise message }
game = EltenGameRoom::GAME_REGISTRY.build('deathmatch')

%w[en pl].each do |language|
  $option_host_language = language
  GameRoomTestLocalization.use_language(language)
  definition = game.effective_option_definitions.find { |item| item.key == 'map' }
  assert(definition, 'table creation has no map selector')
  labels = definition.choices.map(&:label)
  names = definition.choices.map { |choice| GameRoomDeathmatch::Maps.fetch(choice.value).name.downcase }
  assert(names == names.sort, 'map selector is not alphabetical by map name')
  assert(labels.uniq.length == labels.length, 'different original maps have indistinguishable selector labels')
  assert(definition.choices.length > 2, 'original RTR maps are missing from the selector')
  assert(definition.choices.map(&:value).uniq.length == definition.choices.length, 'map labels share an unstable identity')
  selected = definition.choices.last.value
  Form.option_encoding_driver = lambda do |form|
    field = form.fields.find { |item| item.is_a?(ListBox) && item.header == definition.label }
    assert(field, 'map selector does not appear in the real table options form')
    assert(field.options == labels, 'table form reordered or renamed maps')
    field.index = labels.length - 1
    form.accept_button.trigger(:press)
  end
  actual = app.send(:configure_game_options, game)
  assert(actual['map'] == selected, 'selected map was not saved in table options')
  Form.option_encoding_driver = lambda do |form|
    field = form.fields.find { |item| item.is_a?(ListBox) && item.header == definition.label }
    assert(field.index == labels.length - 1, 'reopening table options lost the selected map')
    form.accept_button.trigger(:press)
  end
  restored = app.send(:configure_game_options, game, initial_options: actual, submit_label: 'Save changes')
  assert(restored == actual, 'editing map options changed table configuration')
  assert(game.options_from_json(JSON.generate(actual))['map'] == selected, 'replay lost the selected map')
  assert(game.normalize_options({'map' => '../unknown'})['map'] == game.default_options['map'], 'unknown map escaped option validation')
end
puts 'PASS alphabetical RTR map selection through binary table form, edit and replay in EN/PL'
