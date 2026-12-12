require_relative '../../support/darts_rankings'

api = DartsRankingMemoryApi.new
api.define_singleton_method(:schema) do |*args|
  schema = super(*args)
  tables = schema.dig('data', 'server', 'tables')
  tables[GameRoomDartsRankings::Schema::TABLE]['limits'] = {'max_select_limit'=>8}
  tables[GameRoomDartsRankings::Schema::PERSONAL_TABLE]['limits'] = {'max_select_limit'=>2}
  schema
end
feedback = []
store = store_for(api, 'Alice', feedback_requested:->(_) { true }, on_feedback:->(event) { feedback << event })
events = [245, 220, 210, 135].map do |points|
  result_operation(ranking_row("player-#{points}", score:points, time:2500), publish:true)
end
assert(store.write_batch(events.first(3)) == 3, 'Publication did not acknowledge the first three results')
api.table_object.queries.clear
assert(store.write_batch([events.last]) == 1, 'Subsequent result was not processed')
failures = []
failures << 'personal read used public cap' unless api.personal_table.queries.all? { |q| q[:limit] == 2 }
failures << 'scanned public rankings for a result outside both personal top threes' if
  api.table_object.queries.any? { |q| !q[:where].key?('__insertion_user') }
api.table_object.after_select = lambda do |query, _rows|
  raise IOError, 'lost optional placement page' unless query[:where].key?('__insertion_user')
end
winner = result_operation(ranking_row('better', score:255, time:3000), publish:true)
begin
  assert(store.write_batch([winner, {'kind'=>'darts_withdraw', 'match'=>'a' * 32}]) == 2 &&
    feedback.last.dig('personal_record', 'score') == 255 && feedback.last['placements'].empty? &&
    api.table_object.rows.empty?, 'The placement failure lost the personal record or prevented withdrawal')
rescue IOError
  failures << 'optional receipt blocked withdrawal'
end
assert(failures.empty?, failures.join('; '))
api.table_object.after_select = nil
# A conflicting *other* player's duplicate snapshot can invalidate a
# ranking, but it must not prevent Alice removing her own records.
[180, 190].each { |score| api.table_object.seed('Bob', single_record_set(ranking_row('same', score:score, time:2500))) }
assert(store.write_batch([winner, {'kind'=>'darts_withdraw', 'match'=>'b' * 32}]) == 2 &&
  api.table_object.rows.map { |r| r['__insertion_user'] } == %w[Bob Bob], 'Peer snapshot conflict blocked withdrawal')
begin
  store.ranking(difficulty:'normal', category:'triple', fresh:true)
  raise 'Invalid public ranking shown as if complete'
rescue GameRoomDartsRankings::InvalidResult
end
puts 'PASS Darts page limits, optional feedback cost and withdrawal on placement failure'
