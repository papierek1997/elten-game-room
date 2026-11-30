# frozen_string_literal: true
require 'tmpdir'
require_relative '../../../tools/prepare-sound-rts-audio'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

Dir.mktmpdir('power-games-rts-cue-source') do |root|
  cues=GameRoomRTS::Cues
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
  picked=SoundRTSAudioImport.sources(root)
  assert_equal(cues::ALL_IDS,picked.keys)
  assert_equal(47,picked.values.count { |_path,from| from=='soundpack' })
  assert_equal(cues::BASE_IDS,(cues::EVENTS.values.flatten.uniq-cues::MOD_IDS-cues::SPOKEN_IDS).sort)
  cues::MOD_IDS.each { |id| assert_equal([File.join(mod,"#{id}.ogg"),'soundpack'],picked[id]) }
  cues::BASE_IDS.each { |id| assert_equal([File.join(stock,"#{id}.ogg"),'base'],picked[id]) }
  cues::ACTOR_SOURCE.each { |id,(lang,original)| assert_equal(["#{original}.ogg","actor-#{lang}"],[File.basename(picked[id][0]),picked[id][1]]) }
  assert_equal([1068,1093],cues::MOD_IDS-cues::EVENTS.values.flatten)
  File.unlink(File.join(stock,'1330.ogg'))
  assert_raises(RuntimeError){SoundRTSAudioImport.sources(root)}
end
puts 'Sound RTS: mod wins every overlap; only event-specific base fallbacks are selected.'
