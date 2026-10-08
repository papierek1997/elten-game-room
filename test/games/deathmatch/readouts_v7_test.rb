require_relative '../../support/background_help_native'
require_relative '../../support/localization'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'

failures = []
now = 0.0
check = lambda do |label, expected, actual|
  if expected == actual
    puts "PASS #{label}"
  else
    failures << "#{label}: expected #{expected.inspect}, got #{actual.inspect}"
  end
end
build = lambda do |language, players: %w[Alice Bob Carol Dave], teams: nil, scores: [2, 3, 1, 2]|
  GameRoomTestLocalization.use_language(language)
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: players,
    viewer: 0, scores: scores, deaths: [7, 8, 9, 10], teams: teams, finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  surface.fields.first.instance_variable_set(:@clock, -> { now })
  texts, calls = [], []
  surface.define_singleton_method(:speak) { |text| texts << text }
  surface.on_deathmatch_command = ->(command, *args) { calls << [command, *args]; false }
  [surface, texts, calls]
end
row = ->(x = 0.0, y = 0.0) { [x, y, 0.0, 100, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529] }
readout = lambda do |surface, texts, command, rows = nil|
  surface.present({'p' => rows}, '') if rows
  texts.clear
  now += 15.0
  surface.handle_command(command)
  texts.dup
end

{
  'en' => 'Team 1: Alice, Bob, 5 kills. Team 2: Carol, Dave, 3 kills.',
  'pl' => 'Drużyna 1: Alice, Bob, 5 zabójstw. Drużyna 2: Carol, Dave, 3 zabójstwa.'
}.each do |language, text|
  surface, texts = build.call(language, teams: [0, 0, 1, 1])
  check.call("#{language} 2v2 team scores only", [text], readout.call(surface, texts, 'scores'))
end
{
  'en' => 'Team 1: Bob, Carol, 2 kills. Team 2: Alice, 1 kill.',
  'pl' => 'Drużyna 1: Bob, Carol, 2 zabójstwa. Drużyna 2: Alice, 1 zabójstwo.'
}.each do |language, text|
  surface, texts = build.call(language, players: %w[Alice Bob Carol], teams: [1, 0, 0], scores: [1, 2, 0])
  check.call("#{language} uneven teams, team order and seat order", [text], readout.call(surface, texts, 'scores'))
end
surface, texts = build.call('pl', teams: [1, 0, 1, 0], scores: [0, 0, 0, 0])
check.call('Polish zero kills', ['Drużyna 1: Bob, Dave, 0 zabójstw. Drużyna 2: Alice, Carol, 0 zabójstw.'],
  readout.call(surface, texts, 'scores'))
{
  'en' => 'Alice: 2 kills, 7 deaths. Bob: 3 kills, 8 deaths. Carol: 1 kills, 9 deaths. Dave: 2 kills, 10 deaths.',
  'pl' => 'Alice: zabójstwa 2, śmierci 7. Bob: zabójstwa 3, śmierci 8. Carol: zabójstwa 1, śmierci 9. Dave: zabójstwa 2, śmierci 10.'
}.each do |language, text|
  surface, texts = build.call(language)
  check.call("#{language} FFA scores unchanged", [text], readout.call(surface, texts, 'scores'))
end

surface, texts, calls = build.call('en', teams: [0, 0, 1, 1])
dead = row.call(0.1)
dead[3] = 0
check.call('V rounds to whole metres and excludes nearer friend/dead opponent', ['Carol: 137 metres.'],
  readout.call(surface, texts, 'targets', [row.call, row.call(1), row.call(136.6), dead]))
check.call('V retains locate sound for chosen enemy', [['locate', 2]], calls)
surface, texts = build.call('en')
check.call('V English singular and FFA nearest opponent', ['Bob: 1 metre.'],
  readout.call(surface, texts, 'targets', [row.call, row.call(1), row.call(4), dead]))
surface, texts = build.call('pl')
check.call('V Polish whole-metre rounding', ['Bob: 137 metrów.'],
  readout.call(surface, texts, 'targets', [row.call, row.call(136.6), row.call(200), dead]))
{1 => 'metr', 2 => 'metry', 5 => 'metrów', 0 => 'metrów'}.each do |distance, unit|
  check.call("V Polish distance #{distance}", ["Bob: #{distance} #{unit}."],
    readout.call(surface, texts, 'targets', [row.call, row.call(distance), row.call(200), dead]))
end
{
  'en' => '13, 4, your position.',
  'pl' => '13, 4, twoja pozycja.'
}.each do |language, text|
  surface, texts = build.call(language)
  %w[coordinates position].each do |command|
    check.call("#{language} B coordinates first (#{command})", [text],
      readout.call(surface, texts, command, [row.call(12.6, 4.4)]))
  end
end

{'en' => {1 => 'magazine', 2 => 'magazines', 5 => 'magazines', 0 => 'magazines'},
  'pl' => {1 => 'magazynek', 2 => 'magazynki', 5 => 'magazynków', 0 => 'magazynków'}}.each do |language, forms|
  surface, texts = build.call(language)
  forms.each do |clips, unit|
    player = row.call
    player[13] = clips
    ammunition = language == 'pl' ? 'Amunicja 50' : '50 ammunition'
    check.call("#{language} X #{clips} magazines", ["#{ammunition}, #{clips} #{unit}."],
      readout.call(surface, texts, 'ammo', [player]))
  end
  {4 => ['Fists', 'Pięści'], 9 => ['Knife', 'Nóż']}.each do |id, names|
    player = row.call
    player[12], player[4], player[13] = id, -1, -1
    text = language == 'pl' ? 'Bez amunicji.' : 'No ammunition required.'
    check.call("#{language} X melee #{id} without name", [text], readout.call(surface, texts, 'ammo', [player]))
    name = language == 'pl' ? names.last : names.first
    check.call("#{language} Shift+X melee #{id} name only", [name], readout.call(surface, texts, 'weapon'))
  end
  [10, 12].each do |size|
    text = language == 'pl' ? 'Amunicja: 50.' : 'Ammunition: 50.'
    check.call("#{language} X legacy #{size} fields unchanged", [text],
      readout.call(surface, texts, 'ammo', [row.call.first(size)]))
  end
end
GameRoomTestLocalization.use_language('en')
raise failures.join("\n") unless failures.empty?
