require_relative '../../support/krowa_services'

run = KrowaTestGame.new
run.automatic
profile_class = GameRoomGames::KrowaProfile
profile = profile_class.new(run.program, user: 'Alice')
path = profile.instance_variable_get(:@path)
gallery = (1..2000).to_h { |i| ["word#{i}", {'attempts'=>2, 'words'=>["word#{i}"]}] }
run.program.write_json(path, profile.data.merge('gallery'=>gallery))
profile = profile_class.new(run.program, user:'Alice')
initial = run.replay
writes = run.program.writes
method = JSON.method(:generate)
full = 0
begin
  JSON.define_singleton_method(:generate) do |value, *args|
    full += 1 if value.is_a?(Hash) && value.key?('gallery') && value.key?('dictionary_events')
    method.call(value, *args)
  end
  30.times { profile.observe(initial) }
ensure
  JSON.define_singleton_method(:generate, method)
end
assert(full.zero? && run.program.writes == writes && profile.data['gallery'] == gallery,
  "An unchanged game serialized the local gallery #{full} times or wrote a file")
puts 'PASS an unchanged Krowa position does not encode or rewrite unrelated past games'
