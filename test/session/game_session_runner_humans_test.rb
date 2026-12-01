require_relative "../support/game_session_runner_deadline"
require_relative "../../games/scrabble"
require_relative "../../games/taboo"

# Games intentionally without bots still need an independent dealer/timer.
scrabble = GameRoomGames::Scrabble.new
h = NativeRoomHarness.new(game: scrabble, users: %w[Alice Bob],
  options: scrabble.default_options.merge('thinking_time' => 20))
h.start
r = runner_for(h)
clock = RunnerTestClock.new(Time.now.to_i)
r.instance_variable_set(:@clock, clock)
step(h, r, count: 2)
assert(h.replay('Alice').state[:phase] == :playing, 'covered Scrabble did not deal')
# A settled two-person table is still ticked by both workers. Recheck the
# real deadline, but don't repeatedly rebuild the language/set selectors.
guest = runner_for(h, 'Bob')
step(h, guest, 'Bob')
parses = Hash.new(0)
games = [r, guest].map { |runner| runner.instance_variable_get(:@game) }
probe = TracePoint.new(:call) { |ev| parses[ev.self] += 1 if ev.method_id == :options_from_json && games.include?(ev.self) }
probe.enable do
  12.times { step(h, r); step(h, guest, 'Bob') }
end
assert(parses.values.sum <= 2, "Untouched table reparsed game options on every tick: #{parses.values.inspect}")
guest.close

# The passive cache must never share a mutable value, outlive changed source
# bytes, or treat a changed catalog as the same set of choices.
owned = games.first
source = owned.content_registry
catalog = GameRoomContent::Registry.new
source.languages.each { |language| catalog.register_language(language) }
source.packs_for(game_id: owned.id).each { |pack| catalog.register_pack(pack) }
owned.define_singleton_method(:content_registry) { catalog }
row = r.instance_variable_get(:@session)
raw = JSON.generate(scrabble.default_options.merge('thinking_time' => 31))
begin
  r.instance_variable_set(:@session, row.merge('options' => raw))
  parses.clear
  poll = -> { r.send(:context, automatic: true).options }
  probe.enable do
    poll.call['thinking_time'] = 999
    assert(poll.call['thinking_time'] == 31, 'Mutating a returned option leaked into the next poll')
    raw.replace(raw.sub('31', '32'))
    assert(poll.call['thinking_time'] == 32, 'An in-place change to the serialized options was missed')
    catalog.register_language(GameRoomContent::LanguageProfile.new(id: 'zz', label: 'Test', alphabet: %w[a b], normalizer: ->(name) { name }))
    assert(poll.call['thinking_time'] == 32 && parses[owned] == 3, 'Changed content was not revalidated, or an unchanged poll was reparsed')
    assert(r.send(:context).options['thinking_time'] == 32 && parses[owned] == 4, 'Commit/bot contexts reused the passive presentation cache')
  end
ensure
  r.instance_variable_set(:@session, row)
  owned.singleton_class.send(:remove_method, :content_registry)
end
actor = h.replay('Alice').current_player
hand = h.replay('Alice').state[:racks][actor].dup
clock.value += 30
step(h, r)
assert(h.replay('Alice').current_player != actor, 'covered Scrabble did not pass at its deadline')
assert(h.replay('Alice').state[:racks][actor] == hand, 'Scrabble timer played a human tile')
assert(h.replay('Alice').accepted_events.size == h.events('Alice').size, 'Scrabble timeout was rejected')
h.assert_converged('covered Scrabble timeout')
r.close

taboo = GameRoomGames::Taboo.new
h = NativeRoomHarness.new(game: taboo, users: %w[Alice Bob Carol Dave])
h.start
r = runner_for(h)
clock = RunnerTestClock.new(Time.now.to_i)
r.instance_variable_set(:@clock, clock)
step(h, r, count: 2)
current = h.replay('Alice')
assert(current.state[:phase] == :ready, 'covered Taboo did not deal')
giver = current.current_player
# Starting to describe is deliberately human; the runner must not start it.
step(h, r, count: 20)
assert(h.replay('Alice').state[:phase] == :ready, 'Taboo started describing without a person')
h.submit(giver, {'action' => 'start', 'token' => taboo.token(current.state)},
  context: GameRoomGames::ActionContext.new(now: clock.value, table_owner: 'Alice'))
step(h, r)
clock.value += 10
step(h, r)
assert(h.replay('Alice').state[:phase] == :describing, 'covered Taboo missed preparation deadline')
clock.value += 100
step(h, r)
assert(h.replay('Alice').state[:phase] == :review, 'covered Taboo missed end of describing')
step(h, r, count: 20)
assert(h.replay('Alice').state[:phase] == :review, 'runner approved Taboo review for a person')
assert(h.replay('Alice').accepted_events.size == h.events('Alice').size, 'Taboo automatic action was rejected')
h.assert_converged('covered Taboo preparation and timeout')
r.close
puts 'Human-only games: Scrabble and Taboo deal/deadline policies, no automated human choices passed'
