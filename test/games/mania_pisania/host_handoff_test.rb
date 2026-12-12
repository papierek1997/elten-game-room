require_relative '../../support/game_option_editor_native'
require_relative '../../../lib/saved_game_archive'
require_relative '../../../lib/live_session_projections'
require_relative '../../../lib/mania_pisania/client'

game = GameRoomGames::ManiaPisania.new
repo = GameRoomSavedGameArchive::ReplayRepository.new
item = {'text'=>'A shared book', 'title'=>'Example'}
id = "local:#{Digest::SHA256.hexdigest(item['text'])}"
options = game.table_creation_options({'variant'=>'free', 'text'=>'local'}.merge(
  GameRoomTyping::TextSelection.describe(id, item)))
shared = GameRoomTyping::SharedText
parts = shared.fitted_parts(item['text'], max_parts: 1, title: item['title']) { true }
errors = []
[[%w[Alice], 'Alice', 'Host'], [%w[Alice], 'Host', 'Alice'], [%w[Alice Bob], 'Alice', 'Bob']].each do |players, founder, owner|
  session = {'__id'=>83, '__players'=>players, '__table_owner'=>owner, 'options'=>JSON.generate(options)}
  actions = []
  transfer = shared.required?(options, players, owner: founder)
  actions << shared.action_data(0, parts.first) if transfer
  actions << {'action'=>'start', 'round'=>0, 'seed'=>42}
  actions << {'action'=>'save_begin', 'round'=>1, 'save_id'=>'a'*32}
  rows = actions.flat_map { |action| GameRoomActionPayload.commands(game.id, action) }.each_with_index.map do |event, i|
    {'id'=>i+1, 'actor'=>'Alice', 'action'=>event.action, 'value'=>event.value}
  end
  archive = Object.new.extend(GameRoomLiveSessionStore::Projections)
  archive.define_singleton_method(:archive_events_for) { |_| rows }
  record = Struct.new(:sender, :message_id).new(founder, 'previous')
  cases = {
    current: rows.map { |row| row.merge('__authority_user'=>founder, '__insertion_user'=>founder) },
    file: rows.map { |row| GameRoomSessionClock.archived_event(row) },
    restored: archive.send(:archive_projection_events, session.merge('__archive_id'=>'previous'), 83, 91, record)
  }
  cases.each do |kind, events|
    result = game.replay(session, events, repo)
    next if result.accepted_events.size == rows.size && result.state[:saving] && !!result.state[:shared_text] == transfer &&
      result.state[:owner] == owner && result.state[:phase] == :active
    errors << "#{players.size}/#{founder}->#{owner}/#{kind} lost #{rows.size - result.accepted_events.size} event(s)"
  end
  forged = cases[:current].map { |row| row.merge('__insertion_user'=>'Guest') }
  state = game.replay(session, forged, repo).state
  errors << 'Guest controlled setup or pause' if state[:saving] || state[:shared_text] || (transfer && state[:phase] != :setup)
end
# A spectator can start a transfer to the only player and hand the room to
# them after just one packet. The player has a copy of the exact source.
item = {'text'=>'A shared book ' * 135 + 'end', 'title'=>'Example'}
id = "local:#{Digest::SHA256.hexdigest(item['text'])}"
options = game.table_creation_options({'variant'=>'free', 'text'=>'local'}.merge(
  GameRoomTyping::TextSelection.describe(id, item)))
session = {'__id'=>83, '__players'=>%w[Alice], '__table_owner'=>'Alice', 'options'=>JSON.generate(options)}
program = EltenGameRoom.allocate
program.define_singleton_method(:read_json) do |path, default:|
  path == GameRoomTyping::TextLibrary::STORE ? {'texts'=>{id=>item}} : default
end
limits = {'max_stack_entry_bytes'=>4096, 'max_stack_entries'=>100}
transport = Object.new
transport.define_singleton_method(:game_action_limits) { |_| limits }
client = game.build_client(program, transport: transport)
client.bind_screen(session_id:83, table_id:8, owner:'Alice', viewer:'Alice', members:-> { %w[Alice Host] })
parts = shared.parts(item, game_id:game.id, round:0, packet:{session_id:83,actor:'Alice'}, limits:limits)
rows = []
append = lambda do |part, owner|
  GameRoomActionPayload.commands(game.id, shared.action_data(0, part)).each do |event|
    rows << {'id'=>rows.size+1, 'actor'=>'Alice', 'action'=>event.action, 'value'=>event.value,
      '__authority_user'=>owner, '__insertion_user'=>owner}
  end
end
append.call(parts.first, 'Host')
partial = game.replay(session, rows, repo)
client.before_wait(partial, 'Alice')
errors << 'Premature start during partial transfer' if game.automatic_action(partial, 'Alice')
client.before_wait(game.replay(session.merge('__table_owner'=>'Host'), rows, repo), 'Alice')
errors << 'Former owner kept sending text' if client.context_data.key?('typing_text_part')
client.before_wait(partial, 'Alice')
context = GameRoomGames::ActionContext.new(session_id:83, local_data:client.context_data)
next_action = game.automatic_action(partial, 'Alice', context:context)
errors << 'Cannot resume partial transfer after handoff' unless next_action&.[]('part') == parts[1] && parts[1]
parts.drop(1).each { |part| append.call(part, 'Alice') }
ready = game.replay(session, rows, repo)
errors << 'Incomplete shared text after owner change' unless ready.state.dig(:shared_text,'text') == item['text'] &&
  game.automatic_action(ready, 'Alice')&.[]('action') == 'start'
local = NativeOptionTest::Program.new
recovering = game.build_client(local, transport:transport)
recovering.bind_screen(session_id:83, table_id:8, owner:'Alice', viewer:'Alice', members:-> { %w[Alice Host] })
recovering.before_wait(partial, 'Alice')
errors << 'Missing text was made available' unless recovering.context_data.empty?
library = recovering.instance_variable_get(:@library)
library.import_text(item['text'], title:item['title'])
recovering.before_wait(partial, 'Alice')
errors << 'Import of the selected text did not unblock the host' unless recovering.context_data.dig('typing_text_part','part') == parts[1]
raise errors.join('; ') unless errors.empty?
puts 'PASS Typing: historical owner, private solo and shared multiplayer source, save and restored projection'
