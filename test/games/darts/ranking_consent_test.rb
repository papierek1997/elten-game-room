require_relative '../../support/darts_rankings'

api, storage = DartsRankingMemoryApi.new, DartsRankingMemoryStorage.new
build = -> { GameRoomDartsRankings::Service.new(program:Object.new, user:'Alice',
  storage:storage, store:store_for(api, 'Alice'), current_user:-> { 'Alice' }) }
service = build.call
first = result_operation(ranking_row('approved', score:200, time:2500), publish:false)
later = result_operation(ranking_row('private', score:225, time:2400), publish:false)
assert(service.send(:enqueue, first) && service.flush, 'Private record could not be saved')
assert(service.publish_saved_records && service.flush(nil, upload:false), 'Publication was not persisted')
service.close
# A second device saves a private record even in the same second as the first.
other = store_for(api, 'Alice')
other.write_batch([later])
service = build.call
assert(service.flush, "Publication retry failed: #{service.last_error.inspect}")
keys = stored_darts_records(api.table_object.rows.fetch(0)).fetch('normal').values.flatten.map { |r| r['key'] }
assert(keys.uniq == [first['match']], 'A queued consent published a later private result')
assert(service.withdraw_public_records && service.flush && api.table_object.rows.empty?,
  'Withdrawal did not remove the saved public result')
assert(other.write_batch([{'kind'=>'darts_publish_saved', 'match'=>'f' * 32}]) == 1 && api.table_object.rows.empty?,
  'An old pending operation without an approved set read newer private records')
assert(service.publish_saved_records && service.flush(nil, upload:false), 'A second snapshot could not be staged')
api.table_object.lose_ack = true
assert(!service.flush, 'A lost publication acknowledgement was treated as successful')
other.write_batch([result_operation(ranking_row('later', score:250, time:2400), publish:false)])
service.close
assert(build.call.flush, 'Retry after losing a publication acknowledgement failed')
keys = stored_darts_records(api.table_object.rows.fetch(0)).fetch('normal').values.flatten.map { |r| r['key'] }
assert(keys.uniq.sort == [first['match'], later['match']].sort && api.table_object.rows.size == 1,
  'Retry re-read the private records or duplicated a confirmed publication')
puts 'PASS Only personal records already saved when publication was authorized are public'
