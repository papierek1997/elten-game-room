require_relative '../../support/krowa_services'

module EltenAPI
  module Tasks
    class Cancelled < StandardError; end unless const_defined?(:Cancelled, false)
  end
end

game = KrowaTestGame.new
code = 'e' * 64
rounds = Array.new(103) { {word: 'kot', attempts: 2, solved: true} }
%i[rounds summary].product([EltenAPI::Tasks::Cancelled, ArgumentError]).each do |stage, fault|
  tables = KrowaTestTables.new
  store = GameRoomGames::KrowaServerStore.new(server_tables: tables, bank: game.bank, user: 'Alice')
  parts = tables.fetch('krowa_tower_rounds')
  summary = tables.fetch('krowa_tower_scores')
  writes = []
  parts.define_singleton_method(:insert_many) do |rows|
    writes << :rounds
    raise fault, 'test interruption' if stage == :rounds
    super(rows)
  end
  summary.define_singleton_method(:insert) do |row|
    writes << :summary
    raise fault, 'test interruption' if stage == :summary
    super(row)
  end
  detected = begin
    store.publish_tower(run_code: code, participants: %w[Alice Bob], rounds: rounds)
    nil
  rescue StandardError => error
    error
  end
  assert(detected.is_a?(fault), "#{stage}: unexpected error or cancellation was swallowed")
  assert(writes == (stage == :rounds ? [:rounds] : [:rounds,:rounds,:summary]), 'Writes continued after interruption')
  assert(summary.queries.size == 1, 'Unexpected post-interruption confirmation request')
end

# If the first batch was partially committed, do not send later batches until
# the user retries. On retry the original three rows and every later row appear once.
tables = KrowaTestTables.new
store = GameRoomGames::KrowaServerStore.new(server_tables: tables, bank: game.bank, user: 'Alice')
parts = tables.fetch('krowa_tower_rounds')
parts.fail_after = 3
publish = -> { store.publish_tower(run_code: code, participants: %w[Alice Bob], rounds: rounds) }
assert(publish.call == :unavailable && parts.rows.map { |r| r['round'] } == [1,2,3], 'A partial batch was followed by another write')
assert(tables.fetch('krowa_tower_scores').rows.empty?, 'Partial result was made public')
parts.fail_after = nil
assert(publish.call == :published && publish.call == :unchanged, 'Could not safely finish the original submission')
assert(parts.rows.map { |r| r['round'] } == (1..103).to_a, 'Missing or duplicate rounds')
puts 'PASS Word Tower publication: cancel, programming error, partial batches, idempotent retry'
