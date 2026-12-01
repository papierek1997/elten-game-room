require_relative '../support/room_interface'
require_relative '../support/localization'

registry = GameRoomGames::CATALOG
app = EltenGameRoom.allocate
room = Struct.new(:table)
samples = {
  'en'=>%w[Acorn Éclair Elm Zebra],
  'pl'=>%w[Karta Klacz Kłamczuch Koc Łódź Zebra Źródło Żaba],
  'cs'=>%w[Cena Člověče Dáma Domino Hokej Chata Igra Státy Šachy Taboo],
  'es'=>%w[Ábaco Acción Nube Ñandú Oca],
  'ru'=>%w[Дама Ель Ёж Игра Йога Карты]
}
samples.each do |language, expected|
  GameRoomTestLocalization.use_language(language)
  actual = expected.reverse.sort_by { |name| GameRoomGames::Registry.sort_key(name) }
  raise "#{language}: #{actual.inspect}" unless actual == expected
  # Visually identical composed and decomposed strings must sort identically,
  # also when the ELTEN resource loader tags the UTF-8 bytes as binary.
  expected.each do |name|
    key = GameRoomGames::Registry.sort_key(name)
    raise "Encoding changed #{name}" unless key == GameRoomGames::Registry.sort_key(UnicodeNormalize.normalize(name, :nfd).b)
  end
  stats = GameRoomStatisticsScreen.new(program:nil, reader:nil, years_reader:nil, registry:registry)
  raise "#{language}: statistics and catalog disagree" unless stats.send(:game_rows, {'games'=>[]}).map { |r| r[:id] } == registry.ids
  ids = registry.ids
  rows = ids.reverse.map { |id| room.new({'game'=>id}) }
  raise "#{language}: rooms and catalog disagree" unless app.send(:ordered_game_ids, rows) == ids
end
puts 'PASS language-aware game ordering: actual catalogs, equal statistics, digraphs and binary/decomposed labels'
