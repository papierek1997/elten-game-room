require_relative '../../support/game_option_encoding'
require_relative '../../support/deathmatch_rules'
require_relative '../../support/deathmatch_map_audit'

failures = []
check = lambda do |name, &block|
  block.call
  puts "PASS #{name}"
rescue StandardError => error
  failures << name
  warn "FAIL #{name}: #{error.message}"
end
assert = ->(value, message) { raise message unless value }
game = EltenGameRoom::GAME_REGISTRY.build('deathmatch')
repository = GameRepository.new(nil, transport: DeathmatchRulesTest::Transport.new)
%w[rtr_sizemap rtr_squaremap].each do |id|
  check.call("#{id}: hidden from selection but old sessions keep their map") do
    choices = game.effective_option_definitions.find { |d| d.key == 'map' }.choices
    assert.call(choices.none? { |c| c.value == id }, 'test map is still offered')
    session = DeathmatchRulesTest.session(options: {'map' => id})
    replay = game.replay(session, [DeathmatchRulesTest.event('dm_kill', '1:0:1', id: 1)], repository)
    assert.call(replay.state[:options]['map'] == id && replay.state[:scores] == [1, 0], 'old session lost its map or score')
    engine = GameRoomDeathmatch::Engine.new(player_count: 8, map: GameRoomDeathmatch::Maps.fetch(replay.state[:options]['map']))
    engine.step(0.05)
    assert.call(engine.players.all? { |player| engine.walkable?(player.x, player.y) }, 'old session cannot start its engine')
  end
end
check.call('recommendations cover the selectable catalog without eager geometry') do
  maps = GameRoomDeathmatch::Maps
  assert.call(maps.selectable.length == 42, 'unexpected selection count')
  assert.call(maps.selectable.any? { |m| m.id == 'arena' }, 'legacy arena disappeared')
  assert.call(maps.selectable.all? { |m| !m.instance_variable_defined?(:@tiles) }, 'menu expanded map geometry')
  maps.selectable.each do |map|
    area = DeathmatchMapAudit.components(map).first.length
    maximum = [[area / 300, 2].max, 8].min
    minimum = [area <= 12_000 ? 2 : area <= 30_000 ? 3 : area <= 60_000 ? 4 : 6, maximum].min
    range = maps.recommendation(map.id)
    maximum = 6 if map.id == 'rtr_clocktower_wider'
    # The new compact objective arena is deliberately available to all seats;
    # imported-map recommendations retain their original area-based policy.
    maximum = 8 if map.id == GameRoomDeathmatch::Hill::MAP_ID
    assert.call(range == {min_players: minimum, max_players: maximum}, "#{map.id}: recommendation does not match area #{area}")
  end
  assert.call(maps.recommendation('rtr_clocktower') == {min_players: 2, max_players: 6}, 'Clocktower anchor changed')
  assert.call(maps.recommendation('rtr_clocktower_wider') == maps.recommendation('rtr_clocktower'), 'Widened Clocktower changed its recommendation')
end
check.call('recommendation templates are translated once per list, not for every map') do
  measured = GameRoomGames::Deathmatch.new
  translate = measured.method(:_)
  calls = Hash.new(0)
  measured.define_singleton_method(:_) do |text|
    calls[text] += 1 if text.include?('recommended for')
    translate.call(text)
  end
  measured.send(:map_choices)
  assert.call(calls.length == 2 && calls.values.all? { |count| count == 1 }, "repeated template translations: #{calls}")
end
app = EltenGameRoom.allocate
app.define_singleton_method(:read_json) { |_path, default:| default }
app.define_singleton_method(:remember_multiple_choice_options) { |*_arguments| }
app.define_singleton_method(:alert) { |message| raise message }
%w[en pl].each do |language|
  check.call("#{language}: recommendations reach the binary-loaded form") do
    $option_host_language = language
    GameRoomTestLocalization.use_language(language)
    definition = game.effective_option_definitions.find { |d| d.key == 'map' }
    expected = language == 'en' ? 'clocktower, recommended for 2 to 6 players' : 'clocktower, rekomendowane od 2 do 6 osób'
    fixed = language == 'en' ? 'Arena (legacy), recommended for 2 players' : 'Arena (legacy), rekomendowane dla 2 osób'
    labels = definition.choices.to_h { |choice| [choice.value, choice.label] }
    assert.call(labels['rtr_clocktower'] == expected && labels['arena'] == fixed, 'missing translated range or equal-endpoint label')
    assert.call(labels['rtr_clocktower_wider'] == expected.sub('clocktower,', 'clocktower wider,'), 'widened variant label or recommendation missing')
    assert.call(labels['rtr_destruction'].start_with?('destruction (destruction.dat),'), 'duplicate label lost source filename')
    ids = GameRoomDeathmatch::Maps.selectable.reject { |m| m.id == GameRoomDeathmatch::Hill::MAP_ID }.sort_by { |m| [m.name.downcase, m.id] }.map(&:id)
    assert.call(definition.choices.map(&:value) == ids, 'sorting depends on translated suffix')
    Form.option_encoding_driver = lambda do |form|
      field = form.fields.find { |f| f.is_a?(ListBox) && f.header == definition.label }
      assert.call(field && field.options == labels.values, 'real form lost recommendation labels')
      field.options.each { |label| assert.call(label.encoding == Encoding::UTF_8 && (label + ' — wybrane').valid_encoding?, 'binary source encoding leaked') }
      form.accept_button.trigger(:press)
    end
    assert.call(app.send(:configure_game_options, game) == game.default_options, 'recommendations changed defaults')
  end
end
raise "#{failures.length} failed checks: #{failures.join(', ')}" unless failures.empty?
