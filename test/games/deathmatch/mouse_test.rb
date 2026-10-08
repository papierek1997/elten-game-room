require_relative '../../support/ui'
require_relative '../../../lib/game_content'
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_surfaces/deathmatch_surface'

def assert(value, message)
  raise message unless value
end

class DeathmatchMouseDevice
  attr_accessor :foreground, :down
  attr_reader :starts, :stops
  def initialize
    @foreground, @down, @events, @starts, @stops = true, false, [], 0, 0
  end
  def active?; @foreground; end
  def button_down?; @down; end
  def start; @starts += 1; @started = true; end
  def stop; @stops += 1 if @started; @started = false; @events.clear; end
  def running?; !!@started; end
  def drain; events, @events = @events, []; events; end
  def move(x, y = 0); @events << [x, nil, false]; end
  def button(down, modified: false)
    @down = down
    @events << [0, down, modified]
  end
end

spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
surface = GameSurfaces::DeathmatchSurface.new(spec)
assert(defined?(GameRoomDeathmatch::MouseInput), 'Deathmatch has no relative mouse input adapter')
device = DeathmatchMouseDevice.new
mouse = GameRoomDeathmatch::MouseInput.new(device: device)
surface.instance_variable_set(:@mouse, mouse)
held = []
surface.fields.first.define_singleton_method(:key_held?) { |key| held.include?(key) }
surface.fields.first.define_singleton_method(:key_pressed?) { |_key| false }
form = Form.new(surface.fields)
surface.fields.first.focus
surface.input(form)
device.move(40, 100)
input = surface.input(form)
assert(input[:aim] == 10.0, 'Horizontal mouse movement did not turn by a relative angle')
assert(input.values_at(:forward, :strafe, :turn) == [0, 0, 0], 'Mouse movement changed keyboard movement axes')
assert(surface.input(form)[:aim] == 0, 'A mouse delta was applied twice')
device.move(-20)
assert(surface.input(form)[:aim] == -5.0, 'Moving the mouse left did not turn left')
puts 'PASS relative horizontal mouse aiming without keyboard axis changes'

device.button(true)
device.button(false)
assert(surface.input(form)[:fire], 'A mouse click shorter than a frame was lost')
assert(!surface.input(form)[:fire], 'A released mouse click fired twice')
device.button(true)
assert(surface.input(form)[:fire] && surface.input(form)[:fire], 'Held left button did not keep firing')
device.button(false)
assert(!surface.input(form)[:fire], 'Released left button kept firing')
[0x10, 0x11, 0x12, 0x5B, 0x5C].each do |modifier|
  held.replace([modifier])
  device.button(true, modified: true)
  device.move(80)
  input = surface.input(form)
  assert(!input[:fire] && input[:aim] == 0 && !device.running?, 'A modifier chord captured the mouse or fired')
  held.clear
  surface.input(form)
  assert(!surface.input(form)[:fire], 'Modifier-held left button leaked after modifier release')
  device.button(false)
  surface.input(form)
end
device.button(true, modified: true)
device.button(false)
assert(!surface.input(form)[:fire], 'A fully released modified mouse click fired')
form.fields << Button.new('Chat')
device.button(true)
form.index = 1
assert(!surface.input(form)[:fire] && !device.running?, 'Chat retained mouse capture or fire')
form.index = 0
surface.input(form)
assert(!surface.input(form)[:fire], 'Chat-held left button fired on return')
device.button(false)
surface.input(form)
device.button(true)
assert(surface.input(form)[:fire], 'Fresh left click stayed blocked after returning from chat')
device.foreground = false
assert(!surface.input(form)[:fire] && !device.running?, 'Background application retained mouse capture')
device.foreground = true
surface.input(form)
assert(!surface.input(form)[:fire], 'Background-held button fired after foreground return')
device.button(false)
surface.input(form)
form.define_singleton_method(:game_room_background_help?) { true }
device.move(100)
assert(surface.input(form)[:aim] == 0 && !device.running?, 'Help reader retained mouse aiming')
form.define_singleton_method(:game_room_background_help?) { false }
surface.input(form)
surface.deactivate_input
assert(!device.running?, 'Detaching the surface retained mouse capture')
puts 'PASS mouse taps, held fire, release, modifiers, chat, help, foreground and detach guards'

surface.activate_input
surface.input(form)
device.button(true)
surface.fields.first.blur
assert(!device.running?, 'Field blur did not immediately release the mouse')
surface.fields.first.focus
surface.input(form)
assert(!surface.input(form)[:fire], 'Field refocus reused a held button')
stops = device.stops
surface.present({'p' => [[2, 2, 0, 0]]}, '')
assert(!surface.input(form)[:fire] && device.running?, 'A dead player lost mouse ownership or could fire')
assert(device.stops == stops, 'Death released and recaptured the mouse')
surface.present({'p' => [[2, 2, 0, 100]]}, '')
surface.input(form)
assert(!surface.input(form)[:fire], 'Respawning reused a held mouse button')
device.button(false)
surface.input(form)
device.button(true)
assert(surface.input(form)[:fire], 'Fresh mouse press after respawn stayed blocked')
surface.deactivate_input
surface.input(form)
assert(!device.running?, 'Input after detach recaptured the cursor')
puts 'PASS immediate blur, dead-player, respawn and detached mouse isolation'
