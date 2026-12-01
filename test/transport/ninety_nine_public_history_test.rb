require_relative '../support/room_interface'
require_relative '../support/session_runner'
require_relative '../support/clock_event_contract'
require_relative '../../games/ninety_nine'
require_relative '../../lib/table_activity_repository'

players = %w[Alice Bob Carol]
owner = players.first
clock = ClockEventContract::ManualTime.new(1_800_000_000)
game = GameRoomGames::NinetyNine.new
h = NativeRoomHarness.new(game: game, users: players, clock: clock,
  options: game.table_creation_options('starting_tokens'=>10, 'thinking_time'=>20))
h.start
repo = h.repositories.fetch(owner)
transport = h.transports.fetch(owner)
activity = TableActivityRepository.new(server_tables: nil, transport: transport)
room = LobbyRepository::TableSnapshot.new(**transport.room_snapshot(h.table))
screen = GameScreen.new(program: ProgramDouble.new(h.broker.endpoint(owner)), repository: repo, game: game,
  table: h.table, table_owner: owner, session: h.session, activity_repository: activity, room_snapshot_provider: -> {room},
  synchronizer: GameRoomSync::Controller.new(transport: transport, table_id: h.table['__id'], session_id: h.session['__id']))
screen.instance_variable_set(:@room_snapshot, room)
ctx = GameRoomGames::ActionContext.new(random_source: GameRoomRandom::SeededSource.new(147), server_random: true, table_owner: owner)
snapshot = repo.snapshot_for(h.session, read_only: true)
meter = game.class.new
calls = 0
counter = TracePoint.new(:call){|e| calls += 1 if e.self.equal?(meter) && e.method_id == :apply_rule_event}
project = -> {game.replay(snapshot.session, snapshot.events, repo)}
timeout_seen = false
12.times do |i|
  before = project.call
  clock.advance(i == 8 ? 25 : 1)
  ctx.now = clock.session_clock.now(snapshot.session)
  selection = game.automatic_action(before, owner, context: ctx)
  actor = selection ? owner : before.current_player
  if selection && selection['action'] == 'deal'
    h.view(owner).next_random_values = [('%032x' % (9 + i * 19))].pack('H*').bytes.map{|b| b+1}
  end
  selection ||= game.legal_actions(before,actor,context:ctx).max_by{|a|game.bot_action_score(before,actor,a,context:ctx)}
  meter.replay(snapshot.session, snapshot.events, repo)
  h.submit(actor, selection, context: ctx)
  snapshot = repo.snapshot_for(h.session, read_only: true)
  calls = 0
  replay = counter.enable{meter.replay(snapshot.session, snapshot.events, repo)}
  raise "Appended move #{i}: #{calls} rule applications" unless calls == 1
  calls = 0
  warm = counter.enable{meter.replay(snapshot.session, snapshot.events, repo)}
  cold = game.class.new.replay(snapshot.session, snapshot.events.map(&:itself), repo)
  raise 'Cached or warm replay changed an authenticated timed receipt' unless calls.zero? && cold == replay && warm == cold &&
    cold.accepted_events == snapshot.events && snapshot.events.last['value'].include?('~')
  replay.state[:hands][owner].clear
  raise 'Mutable projection poisoned the retained state' unless meter.replay(snapshot.session, snapshot.events, repo) == cold
  e = snapshot.events.last
  (players + ['Observer']).each do |viewer|
    expected = game.history_entries_for_display(cold, viewer).select{|x|x.event_id == repo.event_id(e)}.map(&:text)
    raise 'Per-event announcement disagrees with visible history' unless Array(game.describe_event(e,repo,cold,viewer)) == expected
    if e['action'] == 'turn_timeout'
      loser = before.current_player
      raise 'Timeout addressed to wrong seat' unless expected.include?(loser == viewer ? 'You lose 1 token for running out of time.' : "#{loser} loses 1 token for running out of time.")
      timeout_seen = true
    end
  end
  screen.send(:process_new_events,cold,session:snapshot.session)
  screen.send(:prepare_action_view,cold)
  next unless [4,9].include?(i)
  layout = screen.instance_variable_get(:@layout)
  field = layout.history
  historical = i == 9
  if historical
    layout.form.index = layout.form.fields.index(field)
    field.entry_index = 1
    field.restore_selection(index: field.index + 1, check: field.index + 3)
  end
  caret = [field.entry_index, field.index, field.check, layout.focus_location]
  screen.send(:remember_layout_position)
  message = "Mixed with game history #{i}"
  h.as('Carol'){TableActivityRepository.new(server_tables:nil,transport:h.transports['Carol']).append(table:h.table,kind:'chat',actor:'Carol',message:message)}
  entries = activity.entries_for(h.table,viewer:owner)
  merges = 0
  measure = TracePoint.new(:call){|c|merges += 1 if c.self.equal?(activity) && c.method_id == :merged_history_entries}
  measure.enable{screen.send(:process_new_events,cold,session:snapshot.session);screen.send(:prepare_action_view,cold)}
  raise "Expected one presentation merge, got #{merges}" unless merges == 1
  new_rows = 0
  row_meter = TracePoint.new(:c_call) do |call|
    new_rows += 1 if call.method_id == :initialize && call.self.instance_of?(GameRoomHistory::Entry)
  end
  row_meter.enable { measure.enable { screen.send(:apply_room_snapshot,cold,room,entries) } }
  raise 'Duplicate mixed history or repeated account projection' unless merges==2 && field.items.count{|line|line.include?(message)}==1
  raise "One new chat rebuilt #{new_rows} displayed history entries" if new_rows > 1
  # With no client-only events the form can keep the detached, immutable view
  # owned by the activity repository instead of copying a long array again.
  published = screen.send(:combined_history_entries,cold,read_only:true)
  raise 'Unchanged immutable table history was copied again' unless published.frozen? &&
    published.equal?(screen.send(:combined_history_entries,cold,read_only:true))
  if historical
    raise 'A room refresh moved the selected historical text' unless caret == [field.entry_index,field.index,field.check,layout.focus_location]
  else
    raise 'An unread history no longer follows the tail' unless field.following_tail? && field.entry_index==field.items.size-1
  end
end
raise 'No authenticated timeout in fixture' unless timeout_seen
last = snapshot.events.last
invalid = last.merge('value'=>'invalid clock')
mixed = snapshot.events.take(snapshot.events.size-1) + [invalid,last,last]
same_id = GameRoomSnapshot::EventLog.from_owned(mixed)
clean = game.class.new.replay(snapshot.session,mixed,repo)
raise 'An invalid attempt consumed its ID or its retry was applied twice' unless meter.replay(snapshot.session,same_id,repo)==clean && clean.accepted_events==snapshot.events
puts 'PASS authenticated timed 99 suffixes, retries, targeted speech and chat/history caret'
