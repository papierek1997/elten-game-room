# frozen_string_literal: true
require 'tmpdir'
require_relative '../../../tools/prepare-power-empires-audio'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

Dir.mktmpdir('power-games-power-empires-cue-source') do |root|
  cues=GameRoomPowerEmpires::Cues
  mod=File.join(root,'mods','soundpack','ui','effects')
  stock=File.join(root,'res','ui','effects')
  FileUtils.mkdir_p([mod,stock])
  cues::ACTORS.each_key do |code|
    voices=File.join(root,'res',code=='en' ? 'ui' : "ui-#{code}",'actor')
    FileUtils.mkdir_p(voices)
    cues::SPOKEN_IDS.each { |id| FileUtils.touch(File.join(voices,"#{id}.ogg")) }
  end
  cues::MOD_IDS.each { |id| FileUtils.touch(File.join(mod,"#{id}.ogg")) }
  # The base set also supplies sound numbers overridden by the mod, and
  # unrelated sounds. Neither is a reason to include another recording.
  (cues::ALL_IDS+[9999]).each { |id| FileUtils.touch(File.join(stock,"#{id}.ogg")) }
  picked=PowerEmpiresAudioImport.sources(root)
  assert_equal(cues::ALL_IDS-cues::EXTRA_IDS,picked.keys)
  assert(cues::EXTRA_IDS.none? { |id| picked.key?(id) },'An independent recording was replaced by the upstream bank')
  assert_equal(43,picked.values.count { |_path,from| from=='soundpack' })
  assert_equal(cues::BASE_IDS,(cues::EVENTS.values.flatten.uniq-cues::MOD_IDS-cues::SPOKEN_IDS).sort)
  cues::ACTIVE_MOD_IDS.each { |id| assert_equal([File.join(mod,"#{id}.ogg"),'soundpack'],picked[id]) }
  (cues::BASE_IDS-cues::EXTRA_IDS).each { |id| assert_equal([File.join(stock,"#{id}.ogg"),'base'],picked[id]) }
  cues::ACTOR_SOURCE.each { |id,(lang,original)| assert_equal(["#{original}.ogg","actor-#{lang}"],[File.basename(picked[id][0]),picked[id][1]]) }
  assert_equal([1068,1093],cues::ACTIVE_MOD_IDS-cues::EVENTS.values.flatten)
  assert_equal([],[1050,1064,1307,1308,1321,1327]&picked.keys)
  File.unlink(File.join(stock,'1330.ogg'))
  assert_raises(RuntimeError){PowerEmpiresAudioImport.sources(root)}
end
puts 'Power Empires: mod wins every overlap; only event-specific base fallbacks are selected.'
