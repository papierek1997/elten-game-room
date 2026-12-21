# frozen_string_literal: true
require_relative '../../../lib/power_empires/campaign'
require_relative '../../../tools/support/translation_extractor'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

root = File.expand_path('../../..', __dir__)
warnings = []
entries = Dir.glob('lib/power_empires/*.rb', base: root).flat_map do |name|
  GameRoomTranslationExtractor.extract_source(File.read(File.join(root, name), encoding: 'UTF-8'),
    path: name, warnings: warnings)
end.uniq { |e| [e[:msgctxt], e[:msgid]] }
assert_equal([], warnings)
assert(entries.any? { |e| e[:msgctxt] == 'Power Empires map' })
assert(entries.any? { |e| e[:msgid] == 'To complete this mission, build a second farm and a barracks. You already have one farm.' })

titles = { 'en'=>'The frontier settlement', 'pl'=>'Osada na pograniczu',
  'cs'=>'Pohraniční osada', 'es'=>'El poblado fronterizo', 'ru'=>'Поселение на границе' }
stage = GameRoomPowerEmpires::Campaign::STAGES.first
# ELTEN evaluates bytes, unlike Kernel.require which reads a file as source.
# Without an encoding declaration an en dash combined with a translated title
# raised CompatibilityError before the native map chooser could open.
require_relative '../../../lib/power_empires/map_index'
source=File.binread(File.join(root,'lib/power_empires/map_catalog.rb')).lines.reject { |line| line.start_with?('require_relative') }.join.b
Object.class_eval(source,'native_power_empires_catalog.rb',1)
titles.each do |code, expected_title|
  GameRoomLocalization.boot(directory: File.join(root,'locale'), settings: {'interface_language'=>code})
  assert_equal(code, GameRoomLocalization.primary_language)
  assert_equal(expected_title, stage.name, 'Mission names must follow a language change after loading the game')
  choices=GameRoomPowerEmpires::MapCatalog.choices(8)
  assert_equal(89,choices.length)
  assert_equal(89,choices.map(&:last).uniq.size)
  assert(choices.all? { |_,label| label.encoding==Encoding::UTF_8 && label.valid_encoding? })
  next if code == 'en'
  catalog = GameRoomLocalization::Catalog.new(File.binread(File.join(root, 'locale', "#{code.upcase}.mo")))
  entries.each do |e|
    source = e.fetch(:msgid)
    translation = catalog.translate(source, context: e[:msgctxt])
    assert(!translation.to_s.empty?, "#{code}: missing #{[e[:msgctxt],source].inspect}")
    assert_equal(source.scan(/%\{\w+\}/).sort, translation.scan(/%\{\w+\}/).sort, "#{code}: #{source}")
  end
  if code == 'pl'
    assert_equal('Brydż', GameRoomLocalization.translate('Bridge'))
    {'Bridge'=>'Most','Pass'=>'Przełęcz','Battleship'=>'Pancernik'}.each do |source, expected|
      assert_equal(expected, GameRoomLocalization.translate(source, context:'Power Empires map'))
    end
  end
end
puts "#{entries.size} RTS messages, 5 languages: OK"
