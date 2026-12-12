require_relative '../../support/room_interface'
require_relative '../../support/native_tasks'
require_relative '../../../lib/mania_pisania/client'
require_relative '../../../lib/mania_pisania/survival_rankings_screen'

%w[error client apps].each { |name| require EltenTestHost.file("src/eltenlink/#{name}.rb") }
GameRoomLocalization.boot(settings: {'interface_language'=>'en'}, host_language: 'en')

def loop_update(*); Thread.pass; end

class TableBox < ListBox
  attr_reader :rows, :columns

  def initialize(columns, rows, **options)
    @columns, @rows = columns, rows
    super(rows, **options)
  end
end

class SurvivalRankingServer
  attr_reader :requests, :rows, :definitions
  attr_accessor :before_insert, :after_private_write

  def initialize
    @definitions = Marshal.load(Marshal.dump(GameRoomTyping::SurvivalRankings::TABLES))
    @definitions.each_value { |table| table['permissions'] = table.fetch('permissions').to_h { |name| [name, true] } }
    @rows = @definitions.to_h { |name, _| [name, []] }
    @requests = []
    @ui_thread = Thread.current
  end

  def api_data(method, path, params, headers:, timeout:, cancellation_token:)
    user = headers.fetch('X-Elten-Name')
    assert(headers.fetch('X-Elten-Token') == "token:#{user}", 'The request was not bound to the original Elten account')
    assert(Thread.current != @ui_thread && timeout == 5 && cancellation_token, 'Ranking I/O must use a bounded native task')
    @requests << [user, method, path]
    return {'app'=>{'data'=>{'server'=>{'tables'=>@definitions}}}} if path.end_with?('/schema')

    name = path.match(%r{/tables/([^/]+)/rows})[1]
    if path.end_with?('/query')
      assert(@definitions[name]['visibility'] == 'public', 'A private table was queried for public results')
      difficulty = params.fetch('where').fetch('difficulty')
      rows = @rows.fetch(name).select { |row| row['difficulty'] == difficulty }
      grouped = rows.group_by { |row| row['__insertion_user'] }.map do |owner, entries|
        {'__insertion_user'=>owner, 'score'=>entries.map { |row| row['score'] }.max}
      end
      return {'rows'=>grouped.sort_by { |row| [-row['score'], row['__insertion_user']] }.first(params.fetch('limit'))}
    end
    if method == 'POST'
      values = params.fetch('values')
      @before_insert&.call(name, user, values)
      row = append(name, user, values)
      @read_after_ack = true if @after_private_write && name == GameRoomTyping::SurvivalRankings::PERSONAL
      return {'row'=>row.reject { |key, _| key == '__insertion_user' }}
    end

    if @read_after_ack
      @read_after_ack = @after_private_write = false
      raise EltenLink::Error.new('temporary lost read', code:'temporary')
    end
    filters = JSON.parse(params.fetch('where'))
    assert(filters.fetch('__insertion_user') == user && params.fetch('limit') == 1, 'Record lookup must be account-scoped and bounded')
    selected = @rows.fetch(name).select { |row| filters.all? { |key, value| row[key] == value } }
    {'rows'=>selected.sort_by { |row| [-row['score'], row['__id']] }.first(1)}
  end

  def append(name, user, values)
    row = values.merge('__id'=>@rows.fetch(name).length + 1, '__insertion_user'=>user)
    @rows.fetch(name) << row
    row
  end
end

game = GameRoomGames::ManiaPisania.new
ranked = EltenGameRoom::GAME_REGISTRY.ids.select { |id| EltenGameRoom::GAME_REGISTRY.build(id).supports_leaderboards? }
assert((%w[darts krowa mania_pisania] - ranked).empty?, 'Adding Survival must preserve the existing leaderboards')
GameRoomTyping::SurvivalRankings::TABLES.each do |name, definition|
  assert(EltenGameRoom::SERVER_TABLES.fetch(name) == definition, "Undeclared ranking table: #{name}")
end
program = EltenGameRoom.allocate
def program.server_app_uuid; 'survival-ranking-test'; end
def program.read_json(_path, default:); default; end

database = SurvivalRankingServer.new
table_access = Struct.new(:available?).new(true)
account = ['Alice', 'token:Alice']
store_for_account = -> { GameRoomTyping::SurvivalRankings::Store.new(program,
  server_tables: table_access, account: -> { account }, client: database) }
prompts, published = [], []
client_for = lambda do |confirm_publication, store = store_for_account.call|
  client = game.build_client(program, ranking_store: store)
  client.define_singleton_method(:covered?) { false }
  client.define_singleton_method(:confirm) { |message| prompts << message; confirm_publication }
  client.define_singleton_method(:alert) { |message| published << message }
  client
end

play = lambda do |difficulty, round_results, client, viewer: 'Alice', variant: 'survival'|
  session = {'options'=>JSON.generate(game.normalize_options('variant'=>variant, 'difficulty'=>difficulty, 'rounds'=>0)),
    '__table_owner'=>'Alice'}
  repo = InterfaceGameRepository.new
  events = []
  append = ->(actor, action) do
    GameRoomActionPayload.commands(game.id, action).each do |command|
      events << {'id'=>events.length + 1, 'actor'=>actor, 'action'=>command.action, 'value'=>command.value}
    end
    game.replay(session, events, repo)
  end
  before = database.requests.length
  round_results.each_with_index do |(words, errors), index|
    append.call('Alice', {'action'=>'start', 'round'=>index, 'seed'=>12, 'scoring'=>1})
    %w[Alice Bob].each do |actor|
      replay = append.call(actor, {'action'=>'result', 'round'=>index + 1, 'result'=>{'words'=>words, 'errors'=>errors || 0,
        'wpm'=>40.0, 'elapsed_ms'=>3000, 'levels'=>0, 'assisted'=>false}})
      # After Alice reports, the round is still active. At that point her
      # practice is already finished, as it is on the real client.
      client.after_events(replay, viewer, context:nil) unless replay.state[:phase] == :active && viewer == 'Bob'
    end
  end
  assert(database.requests.length == before, 'A ranking operation ran before the match ended')
  finished = append.call('Alice', {'action'=>'end', 'round'=>round_results.length})
  assert(finished.finished?, 'Fixture did not finish the match')
  2.times { client.after_events(finished, viewer, context:nil) }
ensure
  client.close
end

private_name = GameRoomTyping::SurvivalRankings::PERSONAL
public_name = GameRoomTyping::SurvivalRankings::PUBLIC
database.append(private_name, 'Alice', {'difficulty'=>'easy', 'score'=>5000})
database.append(public_name, 'Legacy', {'difficulty'=>'easy', 'score'=>4800})
play.call('easy', [[22, 5], 19], client_for.call(false))
assert(prompts.length == 1 && prompts.last.include?('22 correct words'), 'The completed round with the most words must be offered')
assert(database.rows[private_name].map { |row| row.values_at('difficulty', 'score') } == [['easy', 5000], ['w:easy', 22]] &&
  database.rows[public_name].map { |row| row['__insertion_user'] } == ['Legacy'],
  'Declining must save the private word count and preserve the legacy rows')

play.call('easy', [22], client_for.call(true))
play.call('easy', [21], client_for.call(true))
assert(prompts.length == 1, 'A tie or lower score was offered from a second client')
play.call('easy', [[23, 5]], client_for.call(true))
play.call('medium', [8], client_for.call(true))
play.call('hard', [5], client_for.call(true))
assert(prompts.length == 4 && published.length == 3, 'Separate difficulties must have separate records')
play.call('easy', [90], client_for.call(true), viewer:'Observer')
play.call('easy', [90], client_for.call(true), variant:'words')
assert(prompts.length == 4, 'An observer or a different variant produced a ranking prompt')

original_store = store_for_account.call
account.replace(['Bob', 'token:Bob'])
assert(!original_store.available_to?('Alice'), 'A disconnected account retained the right to publish')
play.call('easy', [23], client_for.call(true), viewer:'Bob')
assert(prompts.length == 5 && published.length == 4, 'Another account inherits a record from the first account')
database.append(public_name, 'Alice', {'difficulty'=>'w:easy', 'score'=>10})
assert(database.rows[public_name].count { |row| row['difficulty'] == 'w:easy' } == 3, 'Fixture did not include an older public result')

screen = GameRoomTyping::SurvivalRankingsScreen.new(program, server_tables:table_access, store:store_for_account.call)
expected = [
  [%w[1 Alice 23], %w[1 Bob 23]], [%w[1 Alice 8]], [%w[1 Alice 5]]
]
shown = 0
ui_thread = Thread.current
begin
  Form.driver = lambda do |form|
    assert(Thread.current.equal?(ui_thread), 'Ranking forms must stay on the active UI')
    field = form.fields.first
    if field.is_a?(TableBox)
      assert(field.rows == expected.fetch(shown), 'Ranking mixed difficulties or displayed multiple results for one account')
      shown += 1
      form.cancel_button.trigger(:press)
    else
      assert(field.options == %w[Easy Medium Hard], 'A Survival difficulty is missing from the menu')
      field.index = shown if shown < expected.length
      (shown < expected.length ? form.accept_button : form.cancel_button).trigger(:press)
    end
  end
  screen.run
  assert(shown == 3, 'The three leaderboard views did not open')
ensure
  Form.driver = nil
  screen.close
end

account.replace(['Alice', 'token:Alice'])
database.before_insert = lambda do |name, user, values|
  database.append(name, user, values) if name == private_name
end
play.call('easy', [24], client_for.call(true))
assert(prompts.length == 5, 'A concurrent client was offered the same record twice')
database.before_insert = nil

# Switching away during the confirmed write is not a refusal. A reopened
# view gets one offer without publishing while covered or rewriting the best.
covered = false
deferred_store = store_for_account.call
record_now = deferred_store.method(:record)
deferred_store.define_singleton_method(:record) do |difficulty, score, token: nil|
  record_now.call(difficulty, score, token: token).tap { covered = true }
end
interrupted = client_for.call(true, deferred_store)
interrupted.define_singleton_method(:covered?) { covered }
play.call('hard', [26], interrupted)
interrupted_replay = interrupted.instance_variable_get(:@replay)
assert(prompts.size == 5 && database.rows[public_name].none? { |row| row['score'] == 26 }, 'Covered game asked for consent or published')
covered = false
resumed = client_for.call(false)
2.times { resumed.after_events(interrupted_replay, 'Alice', context: nil) }
assert(prompts.size == 6 && prompts.last.include?('26 correct words'), 'Lost or repeated the pending publication question after returning')
play.call('hard', [26], client_for.call(true))
assert(prompts.size == 6 && database.rows[private_name].count { |row| row['score'] == 26 } == 1 &&
  database.rows[public_name].none? { |row| row['score'] == 26 }, 'Declining was not final for that record')
resumed.close

database.after_private_write = true
play.call('hard', [29], client_for.call(true))
assert(prompts.size == 6 && database.rows[private_name].count { |row| row['score'] == 29 } == 1, 'An unverified record asked for consent')
2.times { play.call('hard', [29], client_for.call(true)) }
assert(prompts.size == 7 && database.rows[public_name].count { |row| row['score'] == 29 } == 1,
  'Reopening after a confirmed write must offer that record exactly once')

database.definitions[private_name]['visibility'] = 'public'
before = database.rows[private_name].length
play.call('easy', [25], client_for.call(true))
assert(database.rows[private_name].length == before && prompts.length == 7, 'An unsafe schema was used to store a private record')

provider = Struct.new(:available?).new(false)
runtime = Object.new
program.class.define_singleton_method(:app_runtime) { runtime }
program.class.define_singleton_method(:server_table_access) { provider }
old = store_for_account.call
assert(!old.available_to?('Alice'), 'A retained store ignored the new access denial')
table_access[:available?] = false
provider = Struct.new(:available?).new(true)
assert(old.available_to?('Alice'), 'A retained store ignored a fresh grant from a different entry')
table_access[:available?] = true
runtime = Object.new
provider = nil
assert(!old.available_to?('Alice'), 'The retained store reused an old grant after unloading')
provider = table_access
assert(!old.available_to?('Alice') && store_for_account.call.available_to?('Alice'),
  'Reloading the application restored another runtime’s store')
puts 'PASS Survival rankings: finished matches, private account records, separate difficulties, consent, publication and ties'
