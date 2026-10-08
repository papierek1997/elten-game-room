require 'json'
def _(text); text; end
require_relative '../../../games/deathmatch'
require_relative '../../../lib/game_repository'
require_relative '../../support/deathmatch_rules'

def assert(value, message)
  raise message unless value
end

game = GameRoomGames::Deathmatch.new
fixture = DeathmatchRulesTest
repository = GameRepository.new(nil, transport: fixture::Transport.new)
session = fixture.session(options: {'deathmatch_professions' => 1})
value = JSON.generate([1, 0, 'Bob', 'partisan'])
event = fixture.event('dm_profession', value)
views = 2.times.map { game.replay(session, [event], repository) }
assert(views.all? { |view| view.accepted_events == [event] }, 'Owner-authorized profession choice was not accepted on both clients')
assert(views.map(&:to_h).uniq.length == 1, 'Profession replay differs between clients')
assert(views.first.state[:professions] == [nil, 'partisan'], 'Choice was assigned to the wrong seat or spawned the pending player')
assert(game.replay(session, [event, event], repository).to_h == views.first.to_h, 'Duplicate choice changed the replay')
forged = fixture.event('dm_profession', value, author: 'Bob')
assert(game.replay(session, [forged], repository).accepted_events.empty?, 'Guest bypassed the owner authority')
old = game.replay(fixture.session, [], repository)
assert(old.state[:professions] == %w[soldier soldier], 'Legacy replay waits for a profession event')
puts 'PASS profession owner authority, independent replay agreement, waiting seats, duplicate and legacy defaults'
