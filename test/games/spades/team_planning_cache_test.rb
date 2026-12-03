require_relative '../../support/binary_rule_dictionary'
require_relative '../../../lib/game_simulation'

game = GameRoomGames::Spades.new
calls = 0
original = game.method(:team_assignment)
game.define_singleton_method(:team_assignment) { |*args,**kwargs| calls+=1; original.call(*args,**kwargs) }
state = {players:%w[A B C D], options:game.normalize_options('team_size'=>2)}
first = game.send(:bot_team_assignment,state)
100.times { raise 'Cached assignment changed' unless game.send(:bot_team_assignment,state).equal?(first) }
raise 'Public assignment rebuilt during hypothetical decisions' unless calls==1
state[:options]['team_size']=0
raise 'In-place option change retained team' unless game.send(:bot_team_assignment,state).nil?
raise 'Missing nil-cache invalidation' unless calls==2
100.times { game.send(:bot_team_assignment,state) }
raise 'Solo assignment misses cache' unless calls==2
state[:options]['team_size']=2
state[:players].rotate!
again = game.send(:bot_team_assignment,state)
expected = original.call(state[:options],players:state[:players])
raise 'Roster reorder changed semantic assignment' unless state[:players].all? { |p|again.team_index_for(p)==expected.team_index_for(p) }
raise 'Caller options retained by mutable cache key' unless calls==3
fixture = JSON.parse(File.read(File.expand_path('../../fixtures/contracts/v1/histories.json', __dir__)))
deal = fixture.fetch('cases').find { |entry| entry.fetch('game') == 'spades' }
session = deal.fetch('session').merge('options' => JSON.generate(deal.fetch('options')))
env = GameRoomSimulation::Environment.new(game: game, session: session, events: deal.fetch('events').first(7),
  players: deal.fetch('players'), random_source: GameRoomRandom::SeededSource.new(241))
view, actor = env.replay, env.active_actor
choices = game.legal_actions(view, actor)
raise 'Fixture must offer multiple playable cards' unless view.state[:phase] == :playing && choices.size > 1
decision_calls = Hash.new(0)
%i[bot_nil_table bot_contract_plan].each do |method_name|
  original_method = game.method(method_name)
  game.define_singleton_method(method_name) { |*args| decision_calls[method_name] += 1; original_method.call(*args) }
end
context = game.bot_decision_context(view, actor, plan_round: false)
choices.each { |action| game.bot_action_features(view, actor, action, context: context) }
raise "Public plans recomputed across candidates: #{decision_calls}" unless decision_calls == {bot_nil_table: 1, bot_contract_plan: 1}
puts 'PASS Spades team cache: bounded one entry, ordinary/solo and in-place roster/options invalidation'
