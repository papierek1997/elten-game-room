require_relative '../../support/settings_widget'
require_relative '../../support/localization'
require_relative '../../../developer/entry'
require_relative '../../../lib/deathmatch/test_match_program'

messages = [
  'Checking Deathmatch experience access',
  'Deathmatch experience tables are not available to this client. You are creating a test table. No real XP will be awarded.',
  'This is a Deathmatch test table. Progress is simulated for this match; no real XP is awarded.',
  'This Deathmatch table requires access to experience tables. You can join a test table or create one instead.',
  'Could not check access to Deathmatch experience tables. Please try again. The match mode has not changed.',
  'Before starting a match, the host can change the test levels for everyone at this table. Save applies them to the next match; Cancel discards the changes. Test XP does not affect real XP or rankings.',
  'Advanced options',
  'Delay before continuous turning (milliseconds)',
  'Enter a speed from 1 to 720 degrees per second, an acceleration time from 0 to 3 seconds and a hold delay from 0 to 500 milliseconds. Maximum speed cannot be lower than initial speed. Zero disables the corresponding delay or acceleration.',
  'Read experience and levels'
]
messages << 'Deathmatch requires access to its experience tables. Playing without this access requires a package with developer tools.'
%w[pl cs es ru].each do |language|
  GameRoomTestLocalization.use_language(language)
  messages.each do |message|
    translated = GameRoomContent.utf8(GameRoomLocalization.translate(message.b))
    assert(translated != message && translated.valid_encoding? && !translated.empty?, "#{language}: missing #{message}")
  end
  denied = GameRoomDeathmatch::TestMatch.access_error({}, access: :denied)
  assert(denied == GameRoomLocalization.translate(messages[3]), "#{language}: denial bypassed application dictionary")
  assert(GameRoomLocalization.translate(messages.last.b) != messages.last, "#{language}: package access explanation missing")
  section = GameRoomDeveloper::SettingsSection.new({})
  assert(section.fields.length == 5, 'Removed enable/logging controls returned')
  assert(section.fields.first.options.first == '1', 'Default test main level changed')
end
puts 'PASS translated admission/errors/settings and binary message keys in PL/CS/ES/RU'
