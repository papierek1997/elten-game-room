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
  [false,true].each do |doubles|
    players=doubles ? %w[Alice Bob Carol Dave] : %w[Alice Bob]
    pong=PongHarness.new(players:players,options:{'team_size'=>doubles ? 2 : 0})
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

    ball=AudioBallHarness.new(players:players,options:{'team_size'=>doubles ? 2 : 0})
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
    match=type.new(players:players,viewers:viewers)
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
