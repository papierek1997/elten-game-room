# encoding: UTF-8
require_relative '../support/typing_native_form'

NativeOptionTest.language = 'pl'
program = NativeOptionTest::Program.new
values = GameRoomPreferences.defaults([])
downloads = 0
screen = GameRoomScreens::Settings.new(values, games: [], program: program, table_watch_available: false,
  music_downloader: -> { downloads += 1 })

2.times do |index|
  driver = NativeTypingFormDriver.new(program: program) { screen.wait }
  categories = driver.form.fields.first
  button = driver.form.fields.find { |field| field.is_a?(Button) && field.label == 'Pobierz podkłady dźwiękowe do gier' }
  playback = driver.form.fields.find { |field| field.is_a?(CheckBox) && field.label == 'Odtwarzaj pobrane podkłady dźwiękowe do gier' }
  NativeOptionTest.assert(button && playback && !driver.visible?(button), 'Music download was outside the Sounds category')
  3.times { driver.press([40]) }
  NativeOptionTest.assert(categories.options[categories.index] == 'Dźwięki', 'Could not open Sounds with the keyboard')
  NativeOptionUI.spoken.clear
  driver.focus(button)
  NativeOptionTest.assert(NativeOptionUI.spoken.last.include?(button.label), 'Download button was not announced on focus')
  driver.press([13])
  NativeOptionTest.assert(downloads == index + 1 && driver.form.fields[driver.form.index].equal?(button),
    'Enter did not invoke the download exactly once and keep focus')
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
    NativeOptionTest.assert(driver.finished.fetch('downloaded_game_music') == false, 'Save did not keep the playback edit')
  end
end
puts 'Game soundtrack settings: native Polish focus and speech, Enter, Space, Escape and Save passed.'
