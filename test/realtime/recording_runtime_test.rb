require_relative '../support/ui'
require_relative '../support/recordings'
require_relative '../../lib/recordings/runtime'

class RecordingRuntimeProgram < RecordingTest::Program
  include GameRoomRecordings::Runtime
  class Runtime < TestTaskRuntime
    def initialize
      super('recording-runtime-test')
      @manifest.define_singleton_method(:build_id) {'260'}
    end
  end
  def self.app_runtime; @runtime ||= Runtime.new; end
end
module Session
  def self.name; 'Alice'; end
end unless defined?(Session)

Dir.mktmpdir('pg-recording-runtime-') do |directory|
  program=RecordingRuntimeProgram.new(directory)
  raise 'Fixture incorrectly exposes class runtime as an instance method' if program.respond_to?(:app_runtime)
  game=Struct.new(:recording_audio_kind,:name).new('axel_pong','Axel Pong')
  capture=program.create_game_recording(game,players:%w[Alice Bob],options:{},viewer:'Alice',complete_start:true,
    clock:-> {0.0},context:-> {RecordingTest.context})
  capture.frame(RecordingTest.scene,paused:false)
  value=capture.snapshot.document
  raise 'Wrong runtime build in metadata' unless value['metadata']['build']=='260'
  capture.close

  [:refused, :full].each do |reason|
    work = RecordingTest::Work.new
    available = false
    denied = 0
    original = work.method(:start)
    work.define_singleton_method(:start) do |&block|
      if available
        original.call(&block)
      else
        denied += 1
        raise EltenAPI::Tasks::Busy if reason == :full
        false
      end
    end
    now = 0.0
    meta = GameRoomRecordings::Document.metadata(game: 'axel_pong', game_name: 'Axel Pong', players: %w[Alice Bob])
    recorded = GameRoomRecordings::Capture.new(program: RecordingTest::Program.new(directory), metadata: meta,
      clock: -> { now }, context: -> { RecordingTest.context }, work: work)
    130.times do |index|
      now += 0.05
      available = true if index == 91
      recorded.frame(RecordingTest.scene.merge('tick' => index), paused: false)
    end
    snapshot = recorded.snapshot
    recorded.close
    raise 'Did not exercise queue saturation' if denied.zero?
    timeline = snapshot.document.fetch('timeline')
    raise "Missing or duplicated frames after #{reason}" unless timeline.map { |r| r.dig('data','snapshot','tick') } == (0...130).to_a
    raise 'Consumed snapshot left recording chunks behind' if File.exist?(File.join(directory, 'cache', 'recordings', meta.fetch('id')))
  end
end
RecordingRuntimeProgram.app_runtime.close
cleanup_calls = []
work = RecordingTest::Work.new
available = false
original = work.method(:start)
work.define_singleton_method(:start) do |&block|
  raise EltenAPI::Tasks::Busy unless available
  original.call(&block)
end
builds = 0
cleaner = GameRoomRecordings::CacheCleanup.new { builds += 1; work }
cleaner.tick
raise 'Idle maintenance allocated a task' unless builds.zero?
18.times do |index|
  capture = Object.new
  capture.define_singleton_method(:cleanup_cache) do
    cleanup_calls << index
    raise IOError, 'one unavailable cache file' if index == 2
  end
  cleaner.enqueue(capture)
end
cleaner.tick
raise 'Cleanup should not run when the queue refuses work' unless cleanup_calls.empty?
available = true
4.times { cleaner.tick }
raise 'Saturated cleanup lost later files, interrupted its batch or cleaned twice' unless cleanup_calls == (0...18).to_a
raise 'Idle maintenance kept starting workers' unless builds == 1
puts 'PASS recorder composition: real class-only runtime contract, source manifest build and normal client metadata'
