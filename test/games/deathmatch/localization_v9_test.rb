require_relative '../../support/binary_rules_load'
require_relative '../../../lib/deathmatch/engine'

def assert(value, message)
  raise message unless value
end

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.players.each_with_index do |player, seat|
  player.x, player.y, player.angle = 4.0 + seat * 4, 4.0, 90.0
end
%w[en pl ru].each do |language|
  GameRoomTestLocalization.use_language(language)
  clock = Struct.new(:now).new(100.0)
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  surface.fields.first.instance_variable_set(:@clock, -> { clock.now })
  texts, calls = [], []
  surface.define_singleton_method(:speak) { |text| texts << text }
  surface.on_deathmatch_command = ->(command, *args) { calls << [command, *args]; false }
  surface.present(engine.snapshot, '')
  surface.handle_command('targets')
  assert(calls == [['locate', 1]], 'Binary localized locator did not start a successful readout')
  {15 => 'sekund', 5 => 'sekund', 4 => 'sekundy', 2 => 'sekundy', 1 => 'sekundę'}.each do |seconds, suffix|
    clock.now = 115.0 - seconds + 0.1
    texts.clear
    surface.handle_command('targets')
    expected = if language == 'pl'
      "Lokalizator będzie dostępny za #{seconds} #{suffix}."
    else
      "Locator available in #{seconds} #{seconds == 1 ? 'second' : 'seconds'}."
    end
    assert(texts == [expected], "Binary #{language} cooldown selected the wrong plural: #{texts.inspect}")
    assert(texts.first.encoding == Encoding::UTF_8 && texts.first.valid_encoding?, 'Binary cooldown encoding changed')
    assert(calls == [['locate', 1]], 'Binary cooldown emitted another locate command')
  end
  tips = surface.instance_variable_get(:@default_tips)
  expected = language == 'pl' ? [
    'Q: obróć się do poprzedniego głównego kierunku świata (przeciwnie do ruchu wskazówek zegara).',
    'E: obróć się do następnego głównego kierunku świata (zgodnie z ruchem wskazówek zegara).',
    'Shift+U: obróć się o 90 stopni w lewo.', 'Shift+O: obróć się o 90 stopni w prawo.'
  ] : [
    'Q: turn to the previous cardinal direction (anticlockwise).',
    'E: turn to the next cardinal direction (clockwise).',
    'Shift+U: turn left by 90 degrees.', 'Shift+O: turn right by 90 degrees.'
  ]
  assert((expected - tips).empty?, "Binary #{language} help lost absolute Q/E or relative Shift+U/O")
  assert(tips.all? { |text| text.encoding == Encoding::UTF_8 && text.valid_encoding? }, 'Binary tips have invalid encoding')
end
%w[lib/game_surfaces/deathmatch_surface.rb lib/deathmatch/engine.rb].each do |path|
  assert(BinaryRulesLoad.instance_variable_get(:@loaded)[File.join(BinaryRulesLoad::ROOT, path)], "Source fallback: #{path}")
end
puts 'PASS binary RTR v9 EN/PL/RU fallback: localized locator plurals and silence, absolute Q/E and unchanged relative Shift+U/O tips'
