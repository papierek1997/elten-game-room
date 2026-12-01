require 'tmpdir'
require_relative '../support/settings_widget'
require_relative '../support/native_tasks'
require_relative '../support/recordings'

account = 'Alice'
Session.define_singleton_method(:name) { account }
game = GameRoomGames::AxelPong.new
%i[text audio].product(%i[unchanged before_worker after_write]).each do |kind, change|
  Dir.mktmpdir('recording-account') do |dir|
    account = 'Alice'
    program = EltenGameRoom.allocate
    program.define_singleton_method(:data_path) { |part| File.join(dir, 'data', part) }
    program.define_singleton_method(:cache_path) { |part| File.join(dir, 'cache', part) }
    alerts = []
    program.define_singleton_method(:alert) { |message| alerts << message }
    program.define_singleton_method(:run_network_task) do |*_, **_, &job|
      account = 'Bob' if change == :before_worker
      value = Thread.new { Thread.current.report_on_exception = false; job.call }.value
      account = 'Bob' if change == :after_write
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
    raise "Wrong destination: #{[kind, change, counts]}" unless counts == (change == :before_worker ? [0,0] : [1,0])
    raise 'A different account received a save confirmation or error' unless (change == :unchanged ? result && alerts.one? : !result && alerts.empty?)
  end
end
puts 'PASS replay and text history saves preserve account before work and before confirmation'
