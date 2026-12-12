require_relative '../support/private_table_creation'

errors = []
[[GameRoomGames::Checkers.new, {'rules' => true}],
 [GameRoomGames::Checkers.new, {'rules' => [1]}],
 [GameRoomGames::Makao.new, {'bot_delay' => {}}]].each do |game, damaged|
  app = CreationFormApp.new(game)
  app.define_singleton_method(:read_json) { |_, default:| {game.id => damaged} }
  Form.driver = ->(form) { form.accept_button.trigger(:press) }
  result = app.send(:configure_game_options, game, creating_table: true)
  expected = game.table_creation_options(damaged['rules'].is_a?(Array) ? damaged : {})
  assert(result[:game_options] == expected, "#{game.id}: wrong fallback after damaged preference")
rescue StandardError => error
  errors << [game.id, damaged, error.class, error.message]
end

game = GameRoomGames::Uno.new
app = CreationFormApp.new(game)
entry = {'game' => game.id, 'private_table' => true, 'options' => {'team_seats' => true}}
assert(!GameRoomTablePresets.valid?(entry, game), 'Broken shortcut could create a live table')
[:cancel, :save].each do |step|
  Form.driver = lambda do |form|
    assert(privacy_field(form).checked, 'Repair unexpectedly made the table public')
    (step == :cancel ? form.cancel_button : form.accept_button).trigger(:press)
  end
  fixed = app.send(:edit_table_preset, entry)
  assert(step == :cancel ? !fixed : fixed['private_table'] && GameRoomTablePresets.valid?(fixed, game), 'Invalid repair result')
  assert(app.lobby.creations.empty? && entry['options']['team_seats'] == true, 'Editing changed original or created a room')
rescue StandardError => error
  errors << [game.id, step, error.class, error.message]
end
ducks = GameRoomGames::DuckRacing.new
missing = %w[simon anagram]
assert(ducks.remembered_table_creation_options('challenges' => missing)['challenges'] == missing,
  'A withdrawn selection must remain visible for the player to clear')
assert(errors.empty?, errors.inspect)
puts 'PASS damaged local creation preferences and private preset repair'
