# encoding: UTF-8
require_relative '../support/typing_native_form'
require EltenTestHost.file('src/eapi/quickactions.rb')
EltenAPI::QuickActions.class_variable_set(:@@actions, [])
EltenAPI::QuickActions.class_variable_set(:@@hotkey_actions, nil)

class NativeSoundShortcutDriver < NativeTypingFormDriver
  def tick(owner)
    super
    $activecontrols = [owner, owner.fields[owner.index]]
    owner.__send__(:process_quick_action_hotkeys)
    $lastactivecontrols = $activecontrols.dup
    $activecontrols.clear
  end

  def frame(keys)
    advance(keys, '')
  end
end

NativeOptionTest.language = 'pl'
program = NativeOptionTest::Program.new
values = {'sound_volumes' => {'all' => 80, 'music' => 70, 'game' => 60}}

[false, true].each do |save|
  screen = GameRoomScreens::Settings.new(values, games: [], program: program, table_watch_available: false)
  driver = NativeSoundShortcutDriver.new(program: program) { screen.wait }
  3.times { driver.press([40]) }
  master = driver.form.fields.find { |field| field.is_a?(ListBox) && field.header == 'Wszystkie dźwięki Power Games' }
  music = driver.form.fields.find { |field| field.is_a?(ListBox) && field.header == 'Wszystkie podkłady muzyczne do gier' }
  NativeOptionTest.assert(master && music, 'Missing the native volume controls')
  driver.focus(music)
  focus = driver.form.index
  levels = -> { [master, music].map { |field| field.options[field.index].to_i } }

  driver.press([17, 116]) # Ctrl+F5
  NativeOptionTest.assert(levels.call == [79, 70], 'Ctrl+F5 did not lower the master by one')
  driver.press([16, 116]) # Shift+F5
  NativeOptionTest.assert(levels.call == [79, 69], 'Shift+F5 did not lower music by one')
  NativeOptionTest.assert(NativeOptionUI.spoken.last == 'Wszystkie podkłady muzyczne do gier, 69%', 'Wrong volume announcement')
  driver.press([16, 17, 116])
  NativeOptionTest.assert(levels.call == [79, 69], 'An extra modifier activated a volume shortcut')
  driver.press([17, 117]) # Ctrl+F6
  NativeOptionTest.assert(levels.call == [80, 69], 'Ctrl+F6 did not raise the master by one')
  driver.press([16, 117]) # Shift+F6
  NativeOptionTest.assert(levels.call == [80, 70] && driver.form.index == focus,
    'Shift+F6 raised the wrong volume or moved focus')
  [
    [[17, 116], 0, -1, 'Wszystkie dźwięki Power Games'],
    [[17, 117], 0, 1, 'Wszystkie dźwięki Power Games'],
    [[16, 116], 1, -1, 'Wszystkie podkłady muzyczne do gier'],
    [[16, 117], 1, 1, 'Wszystkie podkłady muzyczne do gier']
  ].each do |keys, group, step, label|
    before = levels.call
    first = before[group] + step
    NativeOptionUI.spoken.clear
    driver.frame(keys)
    NativeOptionTest.assert(levels.call[group] == first, 'Held shortcut did not take effect on first press')
    6.times do
      previous = levels.call[group]
      driver.frame(keys)
      NativeOptionTest.assert([previous, previous + step].include?(levels.call[group]), 'Repeat changed more than one point')
    end
    after = levels.call
    NativeOptionTest.assert((after[group] - before[group]) * step > 2 && after[1 - group] == before[1 - group],
      'Holding the shortcut did not repeatedly change only its group')
    NativeOptionTest.assert(NativeOptionUI.spoken == ["#{label}, #{first}%"], 'Repeats flooded speech')
    # Release the modifier while the function key is still held.
    3.times { driver.frame([keys.last]) }
    NativeOptionTest.assert(levels.call == after && NativeOptionUI.spoken.last == "#{label}, #{after[group]}%",
      'Release did not stop repeats and announce the final level')
    driver.frame([])
  end
  master_level, music_level = levels.call
  playback = driver.form.fields.find { |field| field.is_a?(CheckBox) && field.label == 'Odtwarzaj muzykę w Power Games' }
  driver.frame([16, 118]) # Shift+F7
  6.times { driver.frame([16, 118]) }
  driver.frame([])
  NativeOptionTest.assert(playback.checked && NativeOptionUI.spoken.last == 'Włączono muzykę w Power Games.',
    'Holding Shift+F7 did not toggle music exactly once')
  mute = driver.form.fields.find { |field| field.is_a?(CheckBox) && field.label == 'Wycisz wszystkie dźwięki Power Games' }
  NativeOptionTest.assert(mute && !mute.checked && driver.visible?(mute), 'Mute did not start unchecked')
  driver.press([17, 118])
  NativeOptionTest.assert(mute.checked && NativeOptionUI.spoken.last == 'Wyciszono dźwięki Power Games.',
    'Ctrl+F7 did not stage a mute in the current form')
  NativeOptionTest.assert(program.writes.empty? && values['sounds_muted'].nil?, 'Mute bypassed Save/Cancel')
  driver.frame([17, 116, 37])
  NativeOptionTest.assert(EltenAPI::KeyboardState.first_pressed?(37), 'Volume adjustment swallowed a simultaneous arrow')
  driver.frame([])
  master_level -= 1
  if save
    driver.focus(driver.form.accept_button)
    driver.press([13])
    saved = driver.finished
    NativeOptionTest.assert(saved.fetch('sound_volumes').values_at('all', 'music', 'game') == [master_level, music_level, 60] &&
      saved.fetch('music_enabled') && saved.fetch('sounds_muted'), 'Save did not keep the mixer edits')
  else
    driver.press([27])
    NativeOptionTest.assert(driver.finished.nil?, 'Escape did not discard the staged music edit')
  end
end
puts 'Native volume shortcuts: one-point steps, repeats, final speech, retained focus and Save/Cancel passed.'
