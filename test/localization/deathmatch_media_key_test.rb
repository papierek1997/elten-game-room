require_relative '../support/assertions'
require_relative '../support/localization'
require_relative '../../lib/deathmatch/preferences'
include GameRoomTest::Assertions

expected = {'en' => 'Media Play', 'pl' => 'Odtwarzanie multimediów', 'cs' => 'Přehrávání médií',
  'es' => 'Reproducir medios', 'ru' => 'Воспроизведение медиа'}
expected.each do |language, label|
  GameRoomTestLocalization.use_language(language)
  assert_equal(label, GameRoomDeathmatch::Preferences.key_name(0xFA))
  assert(GameRoomLocalization.translate('Play') != label, 'Tournament Play became a media-key label')
end
GameRoomTestLocalization.use_language('pl')
assert_equal('Zagraj', GameRoomLocalization.translate('Play'))
puts 'PASS five languages distinguish tournament Play from the Deathmatch media keyboard key'
