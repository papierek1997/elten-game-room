require_relative '../../support/deathmatch_keyboard'
require_relative '../../support/deathmatch_settings'
require_relative '../../../lib/deathmatch/settings'

prefs = GameRoomDeathmatch::Preferences
defaults = prefs.normalize(nil)
[nil, '50', -1, Float::NAN, Float::INFINITY, {}, Complex(1, 2)].each do |bad|
  %w[turn_start_speed turn_max_speed turn_ramp turn_hold_delay_ms].each do |key|
    assert(prefs.normalize(key => bad)[key] == defaults[key], "Invalid #{key} accepted: #{bad}")
  end
end
assert(prefs.normalize('turn_step' => 4)['turn_step'] == 5, 'Invalid tap step accepted')
assert(prefs.normalize('turn_hold_delay_ms' => 501)['turn_hold_delay_ms'] == 80, 'Out-of-range hold delay accepted')
assert(prefs.normalize('turn_start_speed' => 300, 'turn_max_speed' => 100)['turn_max_speed'] == 300,
  'Corrupt settings permit a decreasing acceleration curve')

[1, 2, 3, 5].product([0, 0.5, 3], [0, 80, 120, 500]).each do |step, ramp, delay|
  [false, true].each do |assist|
    settings = {'turn_step' => step, 'turn_start_speed' => 40, 'turn_max_speed' => 300,
      'turn_ramp' => ramp, 'turn_hold_delay_ms' => delay, 'aim_assist' => assist}
    [20, 50, 144].each do |fps|
      h = DeathmatchTurnSpeedCase.new
      h.field.apply_preferences(settings)
      h.field.target_source = ->(_heading) { nil }
      h.frame(0, h.press(0x4C), held: [0x4C])
      assert(h.total == step, 'Tap did not use the chosen step')
      fps.times { |n| h.frame((n + 1).to_f / fps, held: [0x4C]) }
      t = 1 - delay / 1000.0
      r = [t, ramp].min
      expected = step + (ramp.zero? ? 300 * t : 40 * r + 260 * r**2 / (2 * ramp) + 300 * [t - ramp, 0].max)
      assert((h.total - expected).abs < 1e-6, "Custom curve differs: step=#{step}, ramp=#{ramp}, assist=#{assist}, fps=#{fps}: #{h.total} != #{expected}")
      h.frame(1.01, [[0x4C, false]])
      before = h.total
      h.frame(2)
      assert(h.total == before, 'Turning continued after key release')
    end
  end
end

# Sound-only mode must not scan or brake, but retains the audio preference.
turn = GameRoomDeathmatch::KeyboardTurn.new
turn.configure('aim_assist' => true, 'aim_brake' => false)
turn.update(1, 0, 0) { raise 'Sound-only mode queried a brake target' }
assert(turn.update(1, 1, 1) { raise 'Sound-only mode queried a brake target' } > 100, 'Sound-only mode stopped turning')

def settings_driver
  EltenAPI::KeyboardState.reset
  $native_tutorial_driver = DeathmatchSettingsDriver.new
end

input = settings_driver
input.key(0x23).key(0x09).key(0x24).key(0x28).key(0x09)
input.key(nil) do |form|
  assert(form.fields[form.index].header.start_with?('Initial turning'), 'Tab did not reach the initial speed')
  form.fields[12].set_text('45')
  form.fields[13].set_text('360')
  form.fields[14].set_text('0,75')
  form.fields[15].set_text('60')
end
input.key(0x0D)
result = GameRoomDeathmatch::Settings.new(nil, hrtf: true, program: Object.new).wait
input.finish
assert(result[:preferences].slice(*GameRoomDeathmatch::TurnSettings::DEFAULTS.keys) ==
  {'turn_step' => 2, 'turn_start_speed' => 45.0, 'turn_max_speed' => 360.0, 'turn_ramp' => 0.75, 'turn_hold_delay_ms' => 60.0}, 'Native save lost custom values')

input = settings_driver
input.key(0x23).key(0x09)
input.key(0x0D) { |form| form.fields[13].set_text('10') }
input.key(nil) do |form|
  assert(form.index == 13, 'Invalid maximum speed was accepted or focused the wrong field')
  form.fields[13].set_text('NaN')
end
input.key(0x0D)
input.key(0x1B) { |form| assert(form.index == 13, 'Invalid numeric input closed the form') }
assert(GameRoomDeathmatch::Settings.new(nil, hrtf: true, program: Object.new).wait.nil?, 'Escape saved invalid values')
input.finish

input = settings_driver
input.key(0x23).key(0x09)
5.times { input.key(0x09) }
input.key(0x0D).key(0x09).key(0x0D)
result = GameRoomDeathmatch::Settings.new(result[:preferences], hrtf: true, program: Object.new).wait
input.finish
assert(result[:preferences].slice(*GameRoomDeathmatch::TurnSettings::DEFAULTS.keys) == GameRoomDeathmatch::TurnSettings::DEFAULTS,
  'Restore defaults did not restore all five turning values')
[-1, 501, 'NaN'].each do |invalid|
  input = settings_driver
  input.key(nil) { |form| form.fields[15].set_text(invalid.to_s); form.accept_button.press }
  input.key(0x1B) { |form| assert(form.index == 15, 'Invalid delay did not focus its field') }
  assert(GameRoomDeathmatch::Settings.new(nil, hrtf: true, program: Object.new).wait.nil?, 'Invalid delay saved')
  input.finish
end
puts 'PASS custom turning at 20/50/144 Hz; assist independence; invalid values; native Save, Escape, reset and decimal comma'
