require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'

def assert(value, message); raise message unless value; end
{49 => 0.85, 25 => 0.59, 1 => 0.33}.each do |health, interval|
  now = 0.0
  program = RadarProgramProbe.new
  program.gain = 0.7
  audio = GameRoomDeathmatch::Audio.new(program, clock: -> { now })
  audio.load
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  engine.configure_professions(%w[berserker soldier])
  engine.players[0].health = health
  audio.update(engine.snapshot, viewer: 0, paused: false)
  entry = program.sounds.find { |id, _, _| id == 'deathmatch_heartbeat_beat' }
  assert(entry && !entry[1] && entry.last.plays == 1, 'Heartbeat is not a new audible one-shot')
  voices = -> { program.sounds.select { |id, _, _| id == 'deathmatch_heartbeat_beat' }.map(&:last) }
  plays = -> { voices.call.sum(&:plays) }
  voice = entry.last
  assert((voice.volume - 0.77).abs < 1e-9 && voice.pan == 0, 'Heartbeat ignores own position or configured gain')

  now = interval - 0.00001
  audio.tick
  assert(plays.call == 1, "Heartbeat at #{health} HP was early")
  now = interval + 0.00001
  audio.tick
  assert(plays.call == 2, "Heartbeat at #{health} HP missed #{interval}s deadline")
  assert(voice.plays == 1, 'Fast heartbeat cut off the still-playing second sound of the previous beat')
  assert(voices.call.length == 2, 'Overlapping full heartbeat has no bounded second voice')
  now += 10
  audio.tick
  assert(plays.call == 3 && voices.call.length == 2, 'Delayed heartbeat caught up with a burst or grew the pool')
  [50, 100, 0].each do |hp|
    engine.players[0].health = hp
    audio.update(engine.snapshot, viewer: 0, paused: false)
    count = plays.call
    now += 2
    audio.tick
    assert(voices.call.none?(&:playing?) && plays.call == count, "Heartbeat continued at #{hp} HP")
  end
  engine.players[0].health = 25
  audio.update(engine.snapshot, viewer: 0, paused: false)
  assert(voices.call.any?(&:playing?), 'Heartbeat did not resume below 50')
  audio.update(engine.snapshot, viewer: 0, paused: true)
  count = plays.call
  now += 2
  audio.tick
  assert(voices.call.none?(&:playing?) && plays.call == count, 'Heartbeat revived on a paused tick')
  audio.update(engine.snapshot, viewer: 1, paused: false)
  assert(voices.call.none?(&:playing?), 'Other profession heard heartbeat')
  audio.close
  assert(voices.call.all?(&:closed), 'Heartbeat voice leaked')
end
puts 'PASS own berserker one-shot heartbeat at 49/25/1 HP, gain, no catch-up, thresholds, pause, privacy and close'

require 'json'
require 'open3'
root = File.expand_path('../../..', __dir__)
asset = GameRoomDeathmatch::Professions::SOUNDS.fetch(:heartbeat_beat)
assert(asset == 'deathmatch_heartbeat_beat', 'Heartbeat mapping is not replaceable in the profession table')
manifest = JSON.parse(File.read(File.join(root, 'manifest.json')))
embedded = JSON.parse(File.read(File.join(root, '__app.rb'))[/=begin Elten3AppInfo\s*(.*?)=end Elten3AppInfo/m, 1])
[manifest, embedded].each do |data|
  assert(data.fetch('required_assets').fetch('sounds').count(asset) == 1, 'Heartbeat manifest missing or duplicated')
end
path = File.join(root, 'Audio', "#{asset}.opus")
data, errors, status = Open3.capture3('ffmpeg', '-v', 'error', '-nostdin', '-i', path, '-f', 'f32le', '-c:a', 'pcm_f32le', '-', binmode: true)
assert(status.success? && errors.empty? && !data.empty?, "Heartbeat does not decode: #{errors}")
peak = 20 * Math.log10(data.unpack('e*').map(&:abs).max)
assert(peak >= -1.5 && peak < 0, "Heartbeat peak is #{peak} dBFS, not near -1")
probe, errors, status = Open3.capture3('ffprobe', '-v', 'error', '-show_streams', '-of', 'json', path)
assert(status.success?, "Heartbeat ffprobe failed: #{errors}")
stream = JSON.parse(probe).fetch('streams').first
assert(stream['codec_name'] == 'opus' && stream['sample_rate'] == '48000' && stream['channels'] == 1, 'Heartbeat format changed')
assert(File.file?(File.join(root, 'Audio/deathmatch_heartbeat_loop.opus')), 'Original heartbeat was removed')
puts "PASS heartbeat manifests, mono Opus 48 kHz decode and peak #{peak.round(4)} dBFS"

require_relative '../../support/deathmatch_client'
h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob], viewers: %w[Alice Bob], native: true,
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
programs = {}
begin
  h.clients.each do |name, client|
    programs[name] = RadarProgramProbe.new
    audio = GameRoomDeathmatch::Audio.new(programs[name], clock: -> { h.now })
    audio.load
    client.instance_variable_set(:@audio, audio)
  end
  h.replay.state[:professions] = %w[berserker soldier]
  h.replay.state[:profession_entries] = [0, 0]
  h.refresh
  h.advance(40)
  engine = h.clients['Alice'].engine
  engine.players[0].health = 49
  h.advance(2)
  heartbeat = programs['Alice'].sounds.find { |id, _, voice| id == asset && voice.playing? }&.last
  assert(heartbeat, 'Real Client snapshot did not start heartbeat below 50')
  assert(programs['Bob'].sounds.none? { |id, _, voice| id == asset && voice.playing? }, 'Guest heard host heartbeat')
  engine.players[0].health = 1
  h.advance(25)
  count = programs['Alice'].sounds.select { |id, _, _| id == asset }.sum { |_, _, voice| voice.plays }
  h.advance(9)
  total = programs['Alice'].sounds.select { |id, _, _| id == asset }.sum { |_, _, voice| voice.plays }
  assert(total > count, 'Real Client did not accelerate heartbeat after HP changed')
  engine.players[0].health, engine.players[0].respawn_left = 0, 2
  h.advance(2)
  assert(!heartbeat.playing?, 'Real dead snapshot retained heartbeat')
  h.clients['Alice'].detach_view
  h.clients['Alice'].tick
  assert(!heartbeat.playing?, 'Detached client tick revived heartbeat')
ensure
  h.close
end
puts 'PASS real Client/Engine/native channel snapshot: berserker health, tempo change, listener privacy, death and detach'
