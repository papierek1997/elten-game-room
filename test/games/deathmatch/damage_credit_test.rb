require_relative '../../../lib/deathmatch/engine'

module DeathmatchDamageCreditTest
  extend self
  def assert(value, message); raise message unless value; end
  credit = GameRoomDeathmatch::DamageCredit.new
  credit.record(0, 2, 29, 0.0)
  assert(credit.assistants(2, 1, 0.0, 100).empty?, 'Less than 30% earned an assist')
  credit.record(0, 2, 1, 0.0)
  assert(credit.assistants(2, 1, 20.0, 100) == [0], 'Exact threshold/window lost an assist')
  assert(credit.assistants(2, 1, 20.001, 100).empty?, 'Expired damage earned an assist')
  assert(credit.assistants(2, 0, 1.0, 100).empty?, 'Killer earned own assist')
  credit.record(1, 2, 50, 2.0)
  assert(credit.assistants(2, 0, 3.0, 100, eligible: ->(_) { false }).empty?, 'Ineligible player earned an assist')
  credit.replace_seat(1)
  assert(credit.assistants(2, 0, 3.0, 100).empty?, 'Replacement inherited damage credit')
  credit.new_life(2)
  assert(credit.assistants(2, 1, 3.0, 100).empty?, 'New life retained damage')

  engine = GameRoomDeathmatch::Engine.new(player_count: 3)
  engine.players.each { |player| player.shield_left = 0 }
  engine.send(:damage, 0, 2, 30)
  engine.send(:damage, 1, 2, 1000)
  kill = engine.drain_kills.fetch(0)
  assert(kill == {id: 1, killer: 1, victim: 2, assists: [0]}, 'Actual damage did not attach assist to kill')
  engine.send(:respawn, 2)
  engine.players[2].shield_left = 0
  engine.send(:damage, 1, 2, 100)
  assert(!engine.drain_kills.fetch(0).key?(:assists), 'Respawn retained previous-life assistance')
  puts 'PASS damage credit: threshold, expiry, replacement, actual damage, kill and respawn'
end
