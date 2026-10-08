require_relative '../../support/ui'
require_relative '../../../lib/game_content'
require_relative '../../../lib/game_surfaces'
path = File.expand_path('../../../lib/game_surfaces/deathmatch_surface.rb', __dir__)
require_relative '../../../lib/game_surfaces/deathmatch_surface' if File.file?(path)

def assert(value, message)
  raise message unless value
end

assert(defined?(GameSurfaces::DeathmatchSurface), 'Deathmatch has no playable surface or join button')
spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena',
  players: %w[Alice Bob], viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
surface = GameSurfaces.build(spec)
field = surface.fields.first
held, pressed, modified = [], [], []
field.define_singleton_method(:key_held?) { |code| held.include?(code) }
field.define_singleton_method(:key_pressed?) { |code| pressed.include?(code) }
field.define_singleton_method(:key_first_pressed?) { |code| pressed.include?(code) }
field.define_singleton_method(:key_released?) { |_code| false }
field.define_singleton_method(:keyboard_modifier_held_when_pressed?) { |code, _modifier| modified.include?(code) }
form = Form.new(surface.fields)
field.focus
held.replace([0x57, 0x44, 0x4B])
pressed.replace(held)
field.update
controls = surface.input(form)
assert(controls.values_at(:forward, :strafe, :fire) == [1, 1, true], 'W/D/K do not produce movement and firing')
held.clear
pressed.replace([0x52])
field.update
assert(surface.input(form)[:commands] == ['reload'], 'A quick reload press was lost')
assert(surface.input(form)[:commands].empty?, 'Reload was consumed twice')
pressed.replace([0x52])
modified.replace([0x52])
field.update
assert(surface.input(form)[:commands].empty?, 'Ctrl+R leaked into reload')
pressed.clear
modified.clear
held.replace([0x57])
field.update
form.fields << Button.new('Chat')
form.index = 1
assert(surface.input(form)[:forward] == 0, 'Chat focus keeps moving the player')
form.index = 0
field.focus
field.update
assert(surface.input(form)[:forward] == 0, 'Returning from chat reused a held key')
held.clear
field.update
held.replace([0x57])
field.update
assert(surface.input(form)[:forward] == 1, 'Fresh movement after release was suppressed')
observer = spec.dup
observer.viewer, observer.can_join = nil, true
visitor = GameSurfaces::DeathmatchSurface.new(observer)
joined = []
visitor.on_deathmatch_command = ->(value) { joined << value }
assert(visitor.fields.length == 2 && visitor.fields.last.label == 'Join game', 'A late visitor has no Join game button')
visitor.fields.last.trigger(:press)
assert(joined == ['join'], 'Join button does not reach the realtime client')
joined_spec = observer.dup
joined_spec.viewer, joined_spec.can_join = 2, false
assert(!visitor.reusable_for?(joined_spec), 'Joining retained a spectator-only field layout')
puts 'PASS deathmatch surface: movement, fire, reload, modifiers, chat, held-key guard and late-join button'
