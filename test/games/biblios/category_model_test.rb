require_relative '../../support/biblios'
game = GameRoomGames::Biblios.new
state = blank_state(game, %w[Alice Bob Carol])
state[:hands]['Alice'] = %w[mE mF mG mH mI]
secured = game.send(:category_strength, state, 'Alice', 'm', state[:hands]['Alice'])
extra = game.send(:category_strength, state, 'Alice', 'm', state[:hands]['Alice'] + ['mD'])
assert((secured - extra).abs < 1e-9, 'Already secured majority still encourages buying redundant cards')
snapshot = Marshal.dump(state)
value = game.send(:category_strength, state, 'Alice', 'p', ['pA'])
state[:hands]['Bob'] = game.send(:master_deck).last(20)
state[:hands]['Carol'] = ['mA']
assert(game.send(:category_strength, state, 'Alice', 'p', ['pA']) == value, 'Actual hidden library size/value changed category inference')
state[:revealed]['Bob'] = %w[pE pF pG pH pI]
assert(game.send(:category_strength, state, 'Alice', 'p', ['pA']) < value, 'Public rival strength did not affect category value')
state = Marshal.load(snapshot)
before = Marshal.dump(state)
game.send(:category_strength, state, 'Alice', 'm', state[:hands]['Alice'])
assert(Marshal.dump(state) == before, 'Probability model changed a library')
state[:revealed]['Bob'] = game.send(:setup_deck, state[:players]) - state[:hands]['Alice']
assert(game.send(:category_strength, state, 'Alice', 'm', state[:hands]['Alice']) == secured,
  'Fully accounted-for inventory made an impossible concealed-size estimate erase a secured majority')

# Exact probabilities are the authoritative result, including zero.
# Compute the approximation once and only when the exact search exhausts its budget.
model = GameRoomBibliosCategoryModel
original = model.method(:win_probability)
begin
  [0.0, 0.5, nil].each do |result|
    model.define_singleton_method(:win_probability) { |*, **| result }
    trial = GameRoomGames::Biblios.new
    trial_state = blank_state(trial, %w[Alice Bob Carol])
    trial_state[:hands]['Alice'] = %w[mE mF]
    marginal_calls = 0
    monitor = TracePoint.new(:call) { |e| marginal_calls += 1 if e.self.equal?(trial) && e.method_id == :marginal_category_probability }
    score = monitor.enable { trial.send(:category_strength, trial_state, 'Alice', 'm', trial_state[:hands]['Alice']) }
    assert(score.finite? && marginal_calls == (result.nil? ? 1 : 0), 'Computed the wrong probability path')
  end
ensure
  model.define_singleton_method(:win_probability, original)
end
puts 'PASS Biblios public probability, secured category saturation, hidden-card/hidden-size isolation and nonmutation'
