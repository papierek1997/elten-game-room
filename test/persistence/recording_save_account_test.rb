require 'tmpdir'
require_relative '../support/host_session'
require_relative '../support/settings_widget'
require_relative '../support/native_tasks'
require_relative '../support/recordings'

account = 'Alice'
Session.define_singleton_method(:name) { account }
game = GameRoomGames::AxelPong.new
%i[text audio].product(%i[unchanged case_only before_worker after_write relog_before relog_after]).each do |kind, change|
  Dir.mktmpdir('recording-account') do |dir|
    account = 'Alice'
    Session.token = 'first test visit'
    program = EltenGameRoom.allocate
    program.define_singleton_method(:data_path) { |part| File.join(dir, 'data', part) }
    program.define_singleton_method(:cache_path) { |part| File.join(dir, 'cache', part) }
    alerts = []
    program.define_singleton_method(:alert) { |message| alerts << message }
    disabled = Object.new
    def disabled.recording_enabled?; false; end
    def disabled.recording; raise 'Save created a disabled recording'; end
    raise 'Saved a disabled recording' if program.save_audio_history(disabled)
    raise 'Missing Ctrl+P guidance' unless alerts == ['Replay recording is off. Press Ctrl+P to enable it.']
    alerts.clear
    program.define_singleton_method(:run_network_task) do |*_, **_, &job|
      account = 'Bob' if change == :before_worker
      account = 'ALICE' if change == :case_only
      Session.token = 'second test visit' if change == :relog_before
      value = Thread.new { Thread.current.report_on_exception = false; job.call }.value
      account = 'Bob' if change == :after_write
      Session.token = 'second test visit' if change == :relog_after
      value
    end
    if kind == :text
      result = program.send(:save_table_history, ['private table'], game: game, players: %w[Alice Carol])
    else
      capture = program.create_game_recording(game, players: %w[Alice Carol], options: game.default_options, viewer: 'Alice',
        complete_start: true, clock: -> { 1.0 }, context: -> { RecordingTest.context.merge('players'=>%w[Alice Carol]) })
      capture.audio('reset', [], {})
      client = Struct.new(:recording).new(capture)
      raise 'Exported a replay before the first court frame' if program.save_audio_history(client)
      raise 'Misreported an early save or ran its worker' unless account == 'Alice' && alerts == ['The recording is not available yet.']
      alerts.clear
      capture.frame(RecordingTest.scene, paused: false)
      result = program.save_audio_history(client)
      capture.close
    end
    counts = %w[Alice Bob].map { |name| account = name; program.recording_library.list.length }
    raise "Wrong destination: #{[kind, change, counts]}" unless counts == (%i[before_worker relog_before].include?(change) ? [0,0] : [1,0])
    raise 'A different visit received a save confirmation or error' unless (%i[unchanged case_only].include?(change) ? result && alerts.one? : !result && alerts.empty?)
  end
end

Dir.mktmpdir('recording-stale-capture') do |dir|
  app = EltenGameRoom.allocate
  app.define_singleton_method(:data_path) { |part| File.join(dir, 'data', part) }
  app.define_singleton_method(:cache_path) { |part| File.join(dir, 'cache', part) }
  jobs = []
  app.define_singleton_method(:alert) { |_| }
  app.define_singleton_method(:run_network_task) { |title, **_, &job| jobs << title; job.call }
  record = ->(other) do
    names = [account, other]
    copy = app.create_game_recording(game, players: names, options: {}, viewer: account,
      complete_start: true, clock: -> { 1.0 }, context: -> { RecordingTest.context.merge('players'=>names) })
    copy.frame(RecordingTest.scene, paused: false)
    Struct.new(:recording).new(copy)
  end
  account = 'Alice'
  first_library = app.recording_library
  first = record.call('First')
  second = record.call('Second')
  first.recording.close
  raise 'An obsolete game can export the previous match' if app.save_audio_history(first) || !jobs.empty?
  raise 'The latest match cannot be saved' unless app.save_audio_history(second) && jobs.one?
  account = 'Bob'
  third = record.call('Third')
  raise 'Obsolete game wrote into the new library' if app.save_audio_history(second) || jobs.size != 1
  raise 'The new user cannot save their own document' unless app.save_audio_history(third)
  raise 'Wrong recording in new library' unless app.recording_library.list.map { |row| row.fetch('players') } == [%w[Bob Third]]
  account = 'Alice'
  Session.token = 'fresh visit'
  raise 'Closed login resurrected its previous private view' if first_library.current?
  raise 'New visit lost its own prior recording' unless app.recording_library.list.map { |row| row.fetch('players') } == [%w[Alice Second]]
  third.recording.close
  raise 'Last capture retained after leaving the room' if app.instance_variable_get(:@current_audio_recording)
end

# The file was read while Alice still owned the view; the native task may
# pump the host loop before returning those rows to the caller.
Dir.mktmpdir('recording-list-account') do |dir|
  [:unchanged, :after_read].each do |change|
    account = 'Alice'
    app = EltenGameRoom.allocate
    library = GameRoomRecordings::Library.new(RecordingTest::Program.new(dir), account: account, current_account: -> { account })
    library.save_text(['Private history'], game_name: 'Scopa') if library.list.empty?
    app.define_singleton_method(:recording_library) { library }
    app.define_singleton_method(:run_network_task) do |*_, **_, &read|
      result = Thread.new(&read).value
      account = 'Bob' if change == :after_read
      result
    end
    ui = GameRoomRecordings::UI.new(app)
    visible = []
    ui.define_singleton_method(:select) { |_title, rows, **_| visible.concat(rows); [:back, 0] }
    ui.library
    if change == :unchanged
      raise 'The owner could not see their own recording' unless visible.one? && visible.first.include?('Scopa')
    else
      raise 'Another account saw the previous library after a completed read' unless visible.empty?
    end
  end
end
puts 'PASS replay and text history saves and library results stay with the initiating account'
