require_relative '../../../games/catalog'
require_relative '../../support/private_simulation'
require_relative '../../support/model_contract'
include GameRoomTest::Assertions

root = File.expand_path('../../..', __dir__)
original = JSON.parse(File.read(File.join(root, 'test/fixtures/contracts/v1/ludo_two_gates.json'), encoding: 'UTF-8'))
letters = JSON.parse(File.read(File.join(root, 'test/fixtures/contracts/v2/ludo_two_gates_base_letters.json'), encoding: 'UTF-8'))
contract = GameRoomTest::ModelContract
random = Random.new(original.fetch('seed'))
SecureRandom.define_singleton_method(:hex) { |n = 16| Array.new(n) { random.rand(256).to_s(16).rjust(2, '0') }.join }
env = GameRoomTest::PrivateSimulation.from_contract(game: GameRoomGames::CATALOG.build('ludo_two_gates'), item: original)
changed = {}
verify = lambda do |reference, index|
  expected = reference.reject { |key, _| %w[action action_actor].include?(key) }
  current = contract.checkpoint(env)
  restored = Marshal.load(Marshal.dump(env.replay))
  restored.history.each do |entry|
    entry.text = entry.text&.sub(/ from base ([AB]) to /) { " from base #{$1 == 'A' ? 1 : 2} to " }
  end
  assert_equal(expected.fetch('replay'), GameRoomTest::ContractValues.digest(restored),
    "Checkpoint #{index}: only the base name in history may differ")
  assert_equal(expected.except('replay'), current.except('replay'),
    "Checkpoint #{index}: base letters changed events, actor, legal moves or RNG")
  changed[index.to_s] = current.fetch('replay') if current.fetch('replay') != expected.fetch('replay')
end
original.fetch('steps').each_with_index do |step, index|
  verify.call(step, index)
  assert_equal(:ok, env.step(step.fetch('action'), actor: step.fetch('action_actor', step.fetch('actor'))))
end
verify.call(original.fetch('final'), original.fetch('steps').length)
assert_equal(original.fetch('events'), env.events, 'Base letters changed the serialized events')
assert_equal(letters, changed)
puts 'PASS Ludo: two gates base letters: every original full hash restored; events, state, legal moves and RNG unchanged'
