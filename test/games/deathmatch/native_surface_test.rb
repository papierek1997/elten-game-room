require_relative '../../support/background_help_native'
require_relative '../../../lib/game_content'
module GameSurfaces
  module ActionEmitter; end
end
require_relative '../../../lib/game_surfaces/deathmatch_surface'

class DeathmatchNativeDriver
  def initialize; @time = 0.0; end
  def tick(_form); snapshot([], []); end
  def state(keys)
    result = "\0" * 256
    keys.each { |code| result.setbyte(code, 0x80) }
    result
  end
  def snapshot(events, held)
    @time += 0.02
    EltenAPI::KeyboardState.update(raw_state: state(held), events: events, now: @time,
      pressed_implies_held: false, synthesize_repeats: false)
    $input_frame_serial = $input_frame_serial.to_i + 1
    $keyboard_state_frame_serial = $input_frame_serial
    $keyboard_state_frame_thread = Thread.current
    $activecontrols = []
  end
  def frame(form, events = [], held: [])
    snapshot(events, held)
    form.update
  end
  def tap(code, modifiers = [])
    modifiers.map { |mod| [mod, true, state([mod])] } +
      [[code, true, state(modifiers + [code])], [code, false]] + modifiers.reverse.map { |mod| [mod, false] }
  end
end

driver = DeathmatchNativeDriver.new
$native_tutorial_driver = driver
EltenAPI::KeyboardState.reset
spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
surface = GameSurfaces::DeathmatchSurface.new(spec)
field = surface.fields.first
chat = EditBox.new('Chat', text: 'Keep this text', quiet: true)
form = GameRoomUI::Form.new([field, chat], quiet: true)
form.game_room_background_help_enabled = true
form.focus
driver.frame(form, [[0x57, true, driver.state([0x57])]], held: [0x57])
assert(surface.input(form)[:forward] == 1, 'Native W does not move forward')
driver.frame(form, [[0x57, false]])
driver.frame(form, driver.tap(0x4B))
assert(surface.input(form)[:fire], 'Native short K press does not fire')
assert(!surface.input(form)[:fire], 'Native short K fires twice')
driver.frame(form, driver.tap(0x52, [0x11]))
assert(surface.input(form)[:commands].empty?, 'A fully released native Ctrl+R reloads the weapon')
driver.frame(form)
driver.frame(form, driver.tap(0x52))
assert(surface.input(form)[:commands] == ['reload'], 'Native reload tap was lost')
driver.frame(form, driver.tap(0x09))
assert(form.fields[form.index].equal?(chat), 'Tab did not reach the chat')
driver.frame(form, [[0x57, true, driver.state([0x57])]], held: [0x57])
assert(surface.input(form)[:forward] == 0, 'Native chat input moves the player')
driver.frame(form, [[0x10, true], [0x09, true]], held: [0x10, 0x09, 0x57])
assert(form.fields[form.index].equal?(field), 'Shift+Tab did not return to playfield')
assert(surface.input(form)[:forward] == 0, 'Returning from native chat leaked W')
driver.frame(form, [[0x10, false], [0x09, false]], held: [0x57])
assert(surface.input(form)[:forward] == 0, 'Chat-held W became active on the next frame')
driver.frame(form, [[0x57, false]])
surface.input(form)
driver.frame(form, [[0x57, true, driver.state([0x57])]], held: [0x57])
assert(surface.input(form)[:forward] == 1, 'Fresh native W remains blocked')
driver.frame(form, [[0x57, false]])
surface.input(form)
form.show_game_room_help
driver.frame(form, [[0x28, true]], held: [0x28])
assert(surface.input(form)[:forward] == 0, 'F1 reader navigation moves the player')
assert(chat.text == 'Keep this text', 'Native game field corrupted chat text')
visitor_spec = spec.dup
visitor_spec.viewer, visitor_spec.can_join = nil, true
visitor = GameSurfaces::DeathmatchSurface.new(visitor_spec)
requests = []
visitor.on_deathmatch_command = ->(name) { requests << name }
visitor_form = GameRoomUI::Form.new(visitor.fields, index: 1, quiet: true)
visitor_form.focus
driver.frame(visitor_form, driver.tap(0x0D))
assert(requests == ['join'], 'Native Enter on Join game does not request entry')
puts 'PASS native Deathmatch Form/Button/KeyboardState: movement, tap firing, modifiers, chat, help and late join'
