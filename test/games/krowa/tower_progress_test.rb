require_relative '../../support/room_interface'
require_relative '../../support/krowa_services'
require_relative '../../support/private_archives'
require_relative '../../support/localization'
require_relative '../../../games/krowa_support/client'

module EltenAPI::Tasks
  def self.run(**_options); yield; end
end

def alert(_message); end

def advance_tower(run)
  round = run.replay.state[:round]
  word = run.context.hidden_submissions.reveal(session_id: 10, round_id: "krowa:#{round}", user: 'Alice').payload['word']
  assert(run.guess(run.replay.current_player, word) == :ok, 'Cannot guess the Tower word')
  3.times { assert(run.automatic == :ok, 'Cannot set up the next Tower round') }
end

def progress_client(run, tables, resources)
  client = run.game.build_client(run.program, server_tables: tables)
  assert(client.start, 'Cannot start publication client')
  client.define_singleton_method(:tower_publication) do |valid|
    GameRoomGames::KrowaTowerPublication.new(resources, valid: valid)
  end
  client.define_singleton_method(:definition_dialog) { |_| }
  client.instance_variable_get(:@leaderboards).define_singleton_method(:show_tower_ranking) { |_| }
  client
end

def assert_tower_status(run, store, expected)
  GameRoomTestLocalization.use_language('pl')
  leaderboard = GameRoomGames::KrowaLeaderboardClient.new(run.program, run.game, store: store)
  rendered = nil
  leaderboard.define_singleton_method(:browse_table) do |columns, rows, **options|
    rendered = [options[:header], columns.fetch(1), rows.first.fetch(columns.index('Stan'))]
  end
  leaderboard.send(:show_tower_ranking, :solo)
  assert(rendered == ['Ranking Wieży Słów solo', 'Gracz', expected], 'The Polish solo ranking rendered the wrong column or status')
ensure
  GameRoomTestLocalization.use_language('en')
end

score = GameRoomGames::KrowaTowerScore
run = KrowaTestGame.new(variant: 'tower', tower_mode: 'solo')
run.automatic
tables = KrowaTestTables.new
resources = PrivateArchiveDouble.new
store = GameRoomGames::KrowaServerStore.new(server_tables: tables, bank: run.bank, user: 'Alice')
row_table = tables.fetch('krowa_tower_scores')
row_table.insert('run_code' => '0' * 64, 'rounds' => 20, 'participants' => '["Alice","Bob"]')
row_table.insert('run_code' => '2' * 64, 'rounds' => 1, 'participants' => '["Alice"]')
assert(store.best_tower_score(:solo) == 1 && store.best_tower_score(:team) == 20, 'Best score crosses mode boundaries')
client = progress_client(run, tables, resources)
Form.driver = ->(_form) { raise 'A tied or lower score offered publication' }
2.times do |completed|
  lost = KrowaTestGame.new(variant: 'tower', tower_mode: 'solo')
  lost.automatic
  completed.times { advance_tower(lost) }
  lost_client = progress_client(lost, tables, resources)
  lost.surrender('Alice'); lost.automatic
  lost_client.after_events(lost.replay, 'Alice', context: lost.context)
  lost_client.close
end
client.game_saved(run.replay, 'Alice')
advance_tower(run)
client.game_saved(run.replay, 'Alice')
assert(resources.list(timeout: 1).empty? && row_table.rows.size == 2, 'A tied score was published')

advance_tower(run)
tables.enabled = false
unavailable = progress_client(run, tables, resources)
unavailable.define_singleton_method(:tower_publication) { |_| raise 'No ranking access: read private publication preferences' }
unavailable.game_saved(run.replay, 'Alice')
unavailable.close
tables.enabled = true
assert(run.guess('Alice', 'rak') == :ok && run.automatic == :ok, 'Cannot check a guess in the unfinished round')
prompted = 0
Form.driver = lambda do |form|
  prompted += 1
  list = form.fields.first
  assert(list.header.include?('publish the progress') && list.index == 0, 'Save did not open the publication choices')
  list.index = 0
  form.accept_button.trigger(:press)
end
resources.lost_reply = true
client.game_saved(run.replay, 'Alice')
resources.lost_reply = false
assert(prompted == 1 && resources.list(timeout: 1).one?, 'A lost acknowledgement duplicated or lost the choice')
published = store.tower_ranking(mode: :solo).first
assert(published['rounds'] == 2 && score.in_progress?(published['run_code']), 'Saved progress did not enter the solo ranking')
assert_tower_status(run, store, 'W toku')
assert(store.published_tower_rounds(published).length == 2 && store.published_tower_rounds(published).all? { |row| row['history_key'] },
  'Published details included the current word or omitted checked attempt lists')
assert(store.published_tower_rounds(published).none? { |row| store.tower_attempt_list(row)[:words].include?('rak') },
  'An unfinished round leaked an attempt into the public history')

client.close
client = progress_client(run, tables, resources)
Form.driver = ->(_form) { raise 'A cold client repeated the publication question' }
client.game_saved(run.replay, 'Alice')
assert(row_table.rows.length == 3, 'Saving the same progress duplicated the score')
advance_tower(run)
row_table.lost_ack = true
client.game_saved(run.replay, 'Alice')
assert(store.tower_ranking(mode: :solo).map { |row| row['rounds'] } == [3], 'A player occupied two solo places')
assert(store.published_tower_rounds(published).length == 2, 'A newer snapshot changed an already selected result')
assert(store.tower_ranking(mode: :team).map { |row| row['rounds'] } == [20], 'Legacy team score moved or solo progress entered team ranking')

run.surrender('Alice'); run.automatic
client.after_events(run.replay, 'Alice', context: run.context)
final = store.tower_ranking(mode: :solo).first
assert(final['rounds'] == 3 && !score.in_progress?(final['run_code']), 'Final result did not replace equal progress')
assert_tower_status(run, store, 'Zakończona')
assert(store.published_tower_rounds(final).length == 4 && store.published_tower_rounds(final).last['solved'] == 0,
  'Final details lost the unguessed round')

row_table.user = 'aLiCe'
row_table.insert('run_code' => '3' * 64, 'rounds' => 2, 'participants' => '["aLiCe"]')
row_table.user = 'Bob'
row_table.insert('run_code' => '4' * 64, 'rounds' => 2, 'participants' => '["Bob"]')
row_table.user = 'Carol'
row_table.insert('run_code' => '5' * 64, 'rounds' => 0, 'participants' => '["Carol"]')
assert(store.tower_ranking(mode: :solo).map { |row| row['__insertion_user'] } == %w[Alice Bob Carol],
  'Best-per-player ranking retained a duplicate account or lost a historically published score')
client.close

finished = KrowaTestGame.new(variant: 'tower', tower_mode: 'solo')
finished.automatic
advance_tower(finished)
finished_tables = KrowaTestTables.new
finished_client = progress_client(finished, finished_tables, PrivateArchiveDouble.new)
Form.driver = lambda do |form|
  list = form.fields.first
  assert(list.header.include?('Completed rounds: 1.'), 'Ending a record run did not ask about its score')
  list.index = 1
  form.accept_button.trigger(:press)
end
finished.surrender('Alice'); finished.automatic
finished_client.after_events(finished.replay, 'Alice', context: finished.context)
assert(finished_tables.fetch('krowa_tower_scores').rows.one?, 'Finishing a record without a save did not publish')
finished_client.close

team = KrowaTestGame.new(variant: 'tower', tower_mode: 'team', players: %w[Alice Bob])
team.automatic
advance_tower(team)
team_tables = KrowaTestTables.new
team_store = GameRoomGames::KrowaServerStore.new(server_tables: team_tables, bank: team.bank, user: 'Alice')
team_client = progress_client(team, team_tables, PrivateArchiveDouble.new)
team_client.define_singleton_method(:tower_publication) { |_| raise 'Team Tower used private progress preferences' }
team_rows = team_tables.fetch('krowa_tower_scores')
progress_code = score.code(score.run_id(team.replay), finished: false)
Form.driver = ->(_form) { raise 'Saving team Tower offered publication' }
team_client.game_saved(team.replay, 'Alice')
assert(team_rows.rows.empty?, 'Saving team Tower published progress')
assert(team_store.publish_tower(run_code: progress_code, participants: team.replay.players,
  rounds: team.replay.state[:completed]) == :unavailable, 'The store accepted a team progress write')
team_rows.insert('run_code' => progress_code, 'rounds' => 12, 'participants' => '["Alice","Bob"]')
assert(team_store.tower_ranking.empty? && team_store.best_tower_score(:team).zero?,
  'Old team progress still counted in the ranking or as a personal best')
prompted = 0
Form.driver = lambda do |form|
  prompted += 1
  list = form.fields.first
  assert(list.header.include?('Completed rounds: 1.'), 'Finishing team Tower did not offer to publish the final score')
  list.index = 1
  form.accept_button.trigger(:press)
end
team.surrender('Alice'); team.automatic
team_client.after_events(team.replay, 'Alice', context: team.context)
team_results = team_store.tower_ranking(mode: :team)
assert(prompted == 1 && team_results.length == 1 && team_results.first['rounds'] == 1 &&
  !score.in_progress?(team_results.first['run_code']), 'Team ranking did not show only the finished result')
GameRoomTestLocalization.use_language('pl')
leaderboard = GameRoomGames::KrowaLeaderboardClient.new(team.program, team.game, store: team_store)
leaderboard.define_singleton_method(:browse_table) do |columns, rows, **|
  assert(columns[1] == 'Uczestnicy' && !columns.include?('Stan') && rows.first.length == columns.length,
    'Team ranking kept the progress status column')
end
leaderboard.send(:show_tower_ranking, :team)
GameRoomTestLocalization.use_language('en')
team_client.close

[:without_attempts, :declined].each do |choice|
  other = KrowaTestGame.new(variant: 'tower', tower_mode: 'solo')
  other.automatic
  resources = PrivateArchiveDouble.new
  tables = KrowaTestTables.new
  client = progress_client(other, tables, resources)
  advance_tower(other)
  Form.driver = ->(form) { form.cancel_button.trigger(:press) }
  client.game_saved(other.replay, 'Alice')
  assert(resources.list(timeout: 1).empty?, 'Escape recorded a permanent choice')
  Form.driver = lambda do |form|
    form.fields.first.index = choice == :declined ? 2 : 1
    form.accept_button.trigger(:press)
  end
  client.game_saved(other.replay, 'Alice')
  client.close
  client = progress_client(other, tables, resources)
  Form.driver = ->(_form) { raise 'A remembered choice opened a second prompt' }
  advance_tower(other)
  client.game_saved(other.replay, 'Alice')
  other.surrender('Alice'); other.automatic
  client.after_events(other.replay, 'Alice', context: other.context)
  rows = tables.fetch('krowa_tower_scores').rows
  details = tables.fetch('krowa_tower_rounds').rows
  if choice == :declined
    assert(rows.empty? && details.empty?, 'A refused run was published after resume or finish')
  else
    assert(rows.size == 3 && rows.all? { |row| row['histories_shared'] == 0 } && details.none? { |row| row['history_key'] },
      'A remembered no-lists choice shared attempts or skipped an update')
  end
  client.close
end
Form.driver = nil
puts 'PASS Word Tower publication: mode best, saved progress, cold consent, refusal, optional histories and final ranking'
