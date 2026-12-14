require_relative '../support/audio_ball_client'
require_relative '../support/recordings'

module RecordingClientFixture
  class << self; attr_accessor :root,:captures; end
end

class Program
  def cache_path(path=''); File.join(RecordingClientFixture.root,path); end
  def manage(_); end
  def release(_); end
  def schedule_recording_cache_cleanup(capture); capture.cleanup_cache; end
  def create_game_recording(game,players:,options:,viewer:,complete_start:,clock:,context:)
    metadata=GameRoomRecordings::Document.metadata(game:game.recording_audio_kind,game_name:game.name,
      players:players,options:options,seat:players.index(viewer),complete_start:complete_start)
    capture=GameRoomRecordings::Capture.new(program:self,metadata:metadata,clock:clock,context:context,work:RecordingTest::Work.new)
    RecordingClientFixture.captures << capture
    capture
  end
end

Dir.mktmpdir('pg-native-recordings-') do |directory|
  RecordingClientFixture.root=directory
  RecordingClientFixture.captures=[]
  chunks=-> { Dir.glob('**/chunk-*.jsonl', base: directory) }
  # One table, independent local choices. Starting in the middle must not
  # replay the previous serve from the rolling list of recent effects.
  match = PongHarness.new(preferences: {'Bob'=>{'record_replays'=>true}})
  begin
    alice, bob, watcher = match.clients.values_at('Alice', 'Bob', 'Watcher')
    raw = alice.instance_variable_get(:@audio)
    raise 'A disabled recorder still wraps the renderer' unless raw.is_a?(PongTestAudio)
    match.advance(120)
    match.press(match.players.fetch(alice.engine.server))
    match.advance(8)
    raise 'The trial did not serve' unless alice.engine.turn.positive?
    raise 'A recorder was started without opt-in' if alice.recording || watcher.recording
    peer = bob.recording
    raise 'Recording was shared between accounts' unless peer && RecordingClientFixture.captures == [peer]
    enable = true
    match.programs['Alice'].define_singleton_method(:show_pong_settings) do |**|
      @pong_preferences = @pong_preferences.merge('record_replays'=>enable)
    end
    alice.show_settings
    match.advance(5)
    capture = alice.recording
    alice.show_settings
    raise 'Reopening unchanged settings replaced the capture' unless capture && alice.recording.equal?(capture)
    lease = capture.snapshot
    enable = false
    alice.show_settings
    match.advance(5)
    raise 'Stopping left the tap or recorder active' unless !alice.recording && alice.instance_variable_get(:@audio).equal?(raw)
    raise 'Stopping interrupted another player' unless peer.equal?(bob.recording)
    doc = lease.document
    raise 'A mid-match start was reported as complete' if doc.dig('metadata','complete_start')
    frames = doc['timeline'].filter_map { |e| e.dig('data','snapshot') }
    raise 'Missing partial flight or old sound included' if frames.empty? || frames.any? { |s| s['fx'].any? { |fx| fx[1]=='serve' } }
    raise 'Recording modified the live event history' unless alice.engine.events.any? { |e| e[1]=='serve' }
    enable = true
    alice.show_settings
    match.advance(6)
    raise 'Resuming reused a closed recorder' unless alice.recording && !alice.recording.equal?(capture)
    raise 'Unexpected capture count' unless RecordingClientFixture.captures.size == 3
  ensure
    lease&.close
    match.close
  end

  # Enabling before the first serve, even as a spectator, retains the
  # opening. This differs from enabling after the serve at the same score.
  before = PongHarness.new
  begin
    before.advance(120)
    %w[Alice Watcher].each do |name|
      before.programs[name].define_singleton_method(:show_pong_settings) do |**|
        @pong_preferences = @pong_preferences.merge('record_replays'=>true)
      end
      before.clients[name].show_settings
    end
    before.advance(8)
    %w[Alice Watcher].each do |name|
      doc = before.clients[name].recording.snapshot.document
      raise "Missing pre-serve start for #{name}" unless doc['metadata']['complete_start']
    end
  ensure
    before.close
  end

  ball = AudioBallHarness.new(preferences: {'Bob'=>{'record_replays'=>true}})
  begin
    alice, bob, watcher = ball.clients.values_at('Alice', 'Bob', 'Watcher')
    raw = ball.audios['Alice']
    raise 'Audio Ball attached a recorder by default' unless alice.instance_variable_get(:@audio).equal?(raw)
    enabled = true
    %w[Alice Watcher].each do |name|
      ball.programs[name].define_singleton_method(:show_audio_ball_settings) do |**|
        @audio_ball_preferences = @audio_ball_preferences.merge('record_replays'=>enabled)
      end
    end
    watcher.show_settings
    confirmed = lambda do
      view = watcher.recording.snapshot
      begin; view.header.fetch('metadata').fetch('complete_start'); ensure; view.close; end
    end
    raise 'Unconfirmed spectator opening' if confirmed.call
    ball.advance(30)
    raise 'Missing confirmed opening' unless confirmed.call
    ball.press('Alice','prepare','up')
    ball.advance(5)
    peer = bob.recording
    raise 'Failed to start unrecorded flight' unless peer && !alice.recording && alice.engine.turn.positive?
    alice.show_settings
    ball.advance(5)
    active = alice.recording
    alice.show_settings
    raise 'Unchanged Audio Ball settings restarted recording' unless active && active.equal?(alice.recording)
    flight = active.snapshot
    enabled = false
    alice.show_settings
    ball.advance(3)
    raise 'Recording remained attached' unless !alice.recording && alice.instance_variable_get(:@audio).equal?(raw)
    raise 'Another account stopped recording' unless peer.equal?(bob.recording)
    doc = flight.document
    raise 'Partial flight labelled complete' if doc.dig('metadata','complete_start')
    raise 'Missing flight' unless doc['timeline'].any? { |event| event.dig('data','snapshot','turn').to_i.positive? }
    enabled = true
    alice.show_settings
    ball.advance(2)
    raise 'Reused closed capture' unless alice.recording && !alice.recording.equal?(active)
  ensure
    flight&.close
    ball.close
  end

  [false,true].each do |doubles|
    players=doubles ? %w[Alice Bob Carol Dave] : %w[Alice Bob]
    pong=PongHarness.new(players:players,options:{'team_size'=>doubles ? 2 : 0},
      preferences:Hash.new({'record_replays'=>true}))
    pong.press('Alice')
    pong.advance(500)
    pong.clients.each do |name,client|
      value=client.recording.snapshot.document
      raise "Missing Pong frames for #{name}" if value['timeline'].none? { |event| event['kind']=='frame' }
      raise 'Wrong Pong seat count' unless value['metadata']['players'].size==players.size
    end
    raise 'The trial never wrote a temporary recording chunk' if chunks.call.empty?
    active=pong.clients.fetch('Alice')
    lease=active.recording.snapshot
    begin
      pong.close
      raise 'A closed Pong client retained a capture' if active.recording
      raise 'Closing Pong discarded an ongoing export' if lease.document['timeline'].empty?
    ensure
      lease.close
    end
    raise 'Pong chunks survived client close and export' unless chunks.call.empty?

    ball=AudioBallHarness.new(players:players,options:{'team_size'=>doubles ? 2 : 0},
      preferences:Hash.new({'record_replays'=>true}))
    ball.advance_for(1)
    ball.press('Alice','up')
    ball.advance_for(8)
    ball.clients.each do |name,client|
      value=client.recording.snapshot.document
      raise "Missing Audio Ball frames for #{name}" if value['timeline'].none? { |event| event['kind']=='frame' }
    end
    active=ball.clients.fetch('Alice')
    ball.close
    raise 'A closed Audio Ball client retained a capture' if active.recording || !chunks.call.empty?
  end
  # A passive observer hasn't witnessed the opening just because the durable
  # score is 0:0. Hold their first receive frame until after the real serve.
  players=%w[Alice Bob]; opening=players+['AtOpen']; viewers=opening+['Late']
  [PongHarness,AudioBallHarness].each do |type|
    match=type.new(players:players,viewers:viewers,preferences:Hash.new({'record_replays'=>true}))
    begin
      flag=->(who) do
        lease=match.clients.fetch(who).recording.snapshot
        begin; lease.header.fetch('metadata').fetch('complete_start'); ensure; lease.close; end
      end
      raise 'Unsynchronized spectator was labelled complete' if flag.call('Late') || flag.call('AtOpen')
      raise 'Missing participant opening' unless flag.call('Alice')
      match.advance(120,names:opening)
      raise 'Dropped the observed opening' unless flag.call('AtOpen')
      server=players.fetch(match.clients.fetch('Alice').engine.server)
      if type==PongHarness
        match.press(server)
      else
        match.surfaces.fetch(server).push('prepare','up')
      end
      match.advance(10,names:opening)
      raise 'Test did not reach a real opening rally' unless match.clients.fetch('Alice').engine.turn.positive? && match.replay.state[:rally]==0
      match.advance(12)
      value=match.clients.fetch('Late').recording.snapshot.document
      raise 'Late spectator did not record the flight' unless value.fetch('timeline').any? do |event|
        frame=event.dig('data','snapshot')
        frame && (type==PongHarness ? frame.dig('b','dy')!=0 : frame['turn'].positive?)
      end
      raise 'The first accepted state promoted a partial recording' if value.fetch('metadata').fetch('complete_start')
      raise 'Earlier observer lost their completed opening' unless flag.call('AtOpen')
    ensure
      match.close
    end
  end
  raise 'A capture was not closed' unless RecordingClientFixture.captures.all? { |c| c.instance_variable_get(:@closed) }
  raise 'Temporary recording chunks survived cleanup' unless chunks.call.empty?
ensure
  RecordingClientFixture.captures.each(&:close)
end
puts 'PASS production audio clients: captured Pong/Audio Ball singles/doubles, complete versus late first-rally recordings, schema and leased-cache cleanup'
