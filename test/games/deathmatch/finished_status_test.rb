require_relative '../../support/ui'
require_relative '../../../lib/game_content'
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_surfaces/deathmatch_surface'

def assert(value, message)
  raise message unless value
end

spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena',
  players: %w[Alice Bob], viewer: 0, scores: [1, 0], deaths: [0, 1], finished: false, can_join: false)
surface = GameSurfaces::DeathmatchSurface.new(spec)

finished = spec.dup
finished.finished = true
surface.present(nil, 'Waiting for the host.')
surface.update_spec(finished)
assert(surface.instance_variable_get(:@status) == 'Game over.', 'Finished arena retained a connection warning')
surface.present(nil, 'Waiting for the host.')
assert(surface.instance_variable_get(:@status) == 'Game over.', 'Late presentation replaced the finished status')
fresh = GameSurfaces::DeathmatchSurface.new(finished)
assert(fresh.instance_variable_get(:@status) == 'Game over.', 'Reopening a finished arena says it is connecting')
puts 'PASS finished Deathmatch status survives reuse, late presentation and reopening'
