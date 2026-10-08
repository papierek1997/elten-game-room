require_relative '../../support/binary_rules_load'
require_relative '../../../lib/deathmatch/engine'

def assert(value, message)
  raise message unless value
end

game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: Object.new)
%w[en pl ru].each do |language|
  GameRoomTestLocalization.use_language(language)
  text = game.rule_sections.flat_map { |section| [section.title, *section.paragraphs] }.join("\n")
  facts = language == 'pl' ? ['Last Man Standing', 'trzema życiami', 'dziesięciosekundowej', 'rykoszet', 'co najmniej trzy osoby',
    'zero zabójstw', 'zdrowie drużyny', 'gospodarz potwierdzi zmianę', 'Power Games'] :
    ['Last Man Standing', 'three lives', 'ten-second pause', 'ricochet', 'at least three humans', 'zero frags',
      'team health', 'host confirms the change', 'Power Games']
  facts.each { |fact| assert(text.include?(fact), "#{language} rules omit #{fact}") }
  assert(!text.include?('Game Room') && !text.include?('Set Frags to win to 5, 10 or 20'), 'Obsolete rules remain')
  %w[team lms].each do |mode|
    replay = game.replay({'__players' => %w[Alice Bob Carol], '__insertion_user' => 'Alice',
      'options' => JSON.generate('mode' => mode)}, [], repository)
    surface = GameSurfaces::DeathmatchSurface.new(game.surface_spec(replay, 'Alice'))
    engine = GameRoomDeathmatch::Engine.new(player_count: 3)
    surface.present(engine.snapshot, '')
    said = []
    surface.define_singleton_method(:speak) { |message| said << message }
    commands = mode == 'team' ? ['team_health'] : %w[health scores]
    commands.each { |command| surface.handle_command(command) }
    expected = if mode == 'team'
      language == 'pl' ? ['Carol 100. Ty 100.'] : ['Carol 100. You 100.']
    elsif language == 'pl'
      ['100 zdrowia. Pozostałe życia: 3.', 'Alice: wygrane rundy: 0, pozostałe życia: 3. Bob: wygrane rundy: 0, pozostałe życia: 3. Carol: wygrane rundy: 0, pozostałe życia: 3.']
    else
      ['100 health. Lives left: 3.', 'Alice: 0 rounds won, 3 lives left. Bob: 0 rounds won, 3 lives left. Carol: 0 rounds won, 3 lives left.']
    end
    assert(said == expected, "Binary #{language}/#{mode} readout: #{said.inspect}")
    assert(said.all? { |message| message.encoding == Encoding::UTF_8 && message.valid_encoding? }, 'Invalid readout encoding')
  end
end
%w[games/deathmatch.rb games/deathmatch_support/seats.rb games/generated/rulebooks/deathmatch.rb lib/game_surfaces/deathmatch_surface.rb].each do |path|
  assert(BinaryRulesLoad.instance_variable_get(:@loaded)[File.join(BinaryRulesLoad::ROOT, path)], "Source fallback: #{path}")
end
puts 'PASS binary EN/PL/RU fallback: integrated rules, Team health and LMS readouts from actual runtime'
