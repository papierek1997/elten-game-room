# encoding: UTF-8
require_relative '../support/typing_native_form'

NativeOptionTest.language = 'pl'
program = NativeOptionTest::Program.new
values = GameRoomPreferences.defaults([]).merge('background_music' => {
  'general' => {'volume' => 37}, 'game' => {'volume' => 62}})
pack = Struct.new(:management_state).new(:absent)
actions = []
screen = GameRoomScreens::Settings.new(values, games: [], program: program, table_watch_available: false,
  music_pack: pack, change_music_pack: ->(removing) { actions << removing; pack.management_state = removing ? :absent : :installed })
download = 'Pobierz podkłady dźwiękowe do gier'
remove = 'Usuń pobrane podkłady dźwiękowe do gier'

2.times do |index|
  driver = NativeTypingFormDriver.new(program: program) { screen.wait }
  categories = driver.form.fields.first
  before, after = index.zero? ? [download, remove] : [remove, download]
  button = driver.form.fields.find { |field| field.is_a?(Button) && field.label == before }
  playback = driver.form.fields.find { |field| field.is_a?(CheckBox) && field.label == 'Odtwarzaj pobrane podkłady dźwiękowe do gier' }
  NativeOptionTest.assert(button && playback && !driver.visible?(button), 'Music download was outside the Sounds category')
  3.times { driver.press([40]) }
  NativeOptionTest.assert(categories.options[categories.index] == 'Dźwięki', 'Could not open Sounds with the keyboard')
  NativeOptionUI.spoken.clear
  driver.focus(button)
  NativeOptionTest.assert(NativeOptionUI.spoken.last.include?(button.label), 'Download button was not announced on focus')
  driver.press([13])
  NativeOptionTest.assert(actions == [false, true].take(index + 1) && driver.form.fields[driver.form.index].equal?(button),
    'Enter did not invoke the indicated action exactly once and keep focus')
  NativeOptionTest.assert(button.label == after && NativeOptionUI.spoken.last.include?(after),
    'The button did not announce the next available action')

  volumes = {'Głośność tła' => 37, 'Głośność podkładów muzycznych do gier' => 62}
  volumes.each do |label, original|
    field = driver.form.fields.find { |control| control.is_a?(ListBox) && control.header == label }
    NativeOptionTest.assert(field && field.options[field.index] == "#{original}%", "Wrong initial value for #{label}")
    driver.focus(field)
    driver.press([38])
    NativeOptionTest.assert(field.options[field.index] == "#{original + 1}%" &&
      NativeOptionUI.spoken.last.include?("#{original + 1}%"), "Up did not increase #{label}")
    2.times { driver.press([40]) }
    NativeOptionTest.assert(field.options[field.index] == "#{original - 1}%" &&
      NativeOptionUI.spoken.last.include?("#{original - 1}%"), "Down did not decrease #{label}")
  end
  driver.focus(playback)
  NativeOptionTest.assert(playback.checked && NativeOptionUI.spoken.last.include?(playback.label),
    'Downloaded playback did not start checked or was not announced')
  driver.press([32])
  NativeOptionTest.assert(!playback.checked, 'Space did not change downloaded playback')
  if index.zero?
    driver.press([27])
    NativeOptionTest.assert(driver.finished.nil?, 'Escape did not discard the playback edit')
  else
    driver.focus(driver.form.accept_button)
    driver.press([13])
    saved = driver.finished
    NativeOptionTest.assert(saved.fetch('downloaded_game_music') == false, 'Save did not keep the playback edit')
    NativeOptionTest.assert(saved.fetch('background_music').values.map { |track| track.fetch('volume') } == [36, 61],
      'Save used the displayed list index instead of the volume')
  end
end
pack.management_state = :partial
driver = NativeTypingFormDriver.new(program: program) { screen.wait }
primary, discard = ['Wznów pobieranie podkładów dźwiękowych do gier', remove].map { |title| driver.form.fields.find { |f| f.is_a?(Button) && f.label == title } }
NativeOptionTest.assert(primary && discard, 'A partial pack must explicitly offer resuming and removing the download')
NativeOptionTest.assert(!driver.visible?(discard), 'Partial download actions leaked outside the Sounds section')
3.times { driver.press([40]) }
NativeOptionTest.assert(driver.visible?(primary) && driver.visible?(discard), 'A partial pack must offer both resume and remove')
driver.focus(discard)
driver.press([13])
NativeOptionTest.assert(actions == [false, true, true] && !driver.visible?(discard) && driver.visible?(primary) &&
  driver.form.fields[driver.form.index].equal?(primary), 'Partial removal must not download again or leave focus on a hidden button')
driver.press([27])
puts 'Game soundtrack settings: download/remove, partial cleanup, volume arrows, Polish speech and Save/Cancel passed.'
