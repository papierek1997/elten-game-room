require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/game_sound_output'
require_relative '../../support/deathmatch/custom_maps'

class DeathmatchMutedProgram < RadarProgramProbe
  class << self
    attr_accessor :mode
    def normalized_settings; {'background_game_sounds' => mode}; end
  end
end
DeathmatchMutedProgram.mode = 'all'
program = DeathmatchMutedProgram.new
game = GameRoomGames::Deathmatch.new
gate = GameRoomSoundOutput.new(program, audio_game: game.audio_game?, covered: -> { true })
audio = GameRoomDeathmatch::Audio.new(program)
begin
  audio.map = GameRoomDeathmatch::Maps.fetch('arena')
  audio.load
  snapshot = GameRoomDeathmatch::Engine.new(player_count: 2).snapshot
  snapshot['fx'] = [[1, 'step', 0, snapshot['p'][0][0], snapshot['p'][0][1], nil]]
  audio.update(snapshot, viewer: 0, paused: false)
  gate.tick
  assert(program.sounds.none? { |_, _, sound| sound.playing? && sound.volume > 0 }, 'Deathmatch bypassed background sound muting')
  assert(game.audio_game?, 'Audio-only background setting cannot identify Deathmatch')
  puts 'PASS Deathmatch uses the shared background sound policy'
ensure
  audio.close
  gate.close
end

%w[none audio all].each do |mode|
  DeathmatchMutedProgram.mode = mode
  program = DeathmatchMutedProgram.new
  covered = false
  now = 0.0
  gate = GameRoomSoundOutput.new(program, audio_game: game.audio_game?, covered: -> { covered })
  audio = GameRoomDeathmatch::Audio.new(program, clock: -> { now })
  begin
    entry = GameRoomDeathmatch::CustomMaps.build(CustomMapFixture.document.serialize)
    map = GameRoomDeathmatch::CustomMaps.load(entry.id, entry.payload)
    audio.map = map
    audio.load
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
    engine.configure_professions(%w[berserker soldier])
    engine.players[0].health = 40
    engine.players[0].x, engine.players[0].y = 4, 4
    engine.players[1].x, engine.players[1].y = 4, 8
    snapshot = engine.snapshot
    snapshot['fx'] = [[1, 'step', 0, 4, 4, nil]]
    audio.update(snapshot, viewer: 0, paused: false)
    audio.announce_weapon(0)
    step = program.sounds.find { |asset, _, sound| asset.start_with?('deathmatch_step') && sound.playing? }.last
    loops = program.sounds.select { |_, looped, sound| looped && sound.playing? }.map(&:last)
    assert(step.volume > 0 && !loops.empty?, 'Fixture did not play a step and world loops')
    original_step = step.volume
    covered = true
    gate.tick
    assert(program.sounds.none? { |_, _, sound| sound.playing? && sound.volume > 0 }, 'Covering leaked an already playing sound') unless mode == 'none'
    now += 1
    snapshot['fx'] = [[2, 'shot', 1, 4, 8, nil]]
    audio.update(snapshot, viewer: 0, paused: false)
    audio.announce_weapon(5, interrupt: true)
    audio.locate(1)
    gate.tick
    audible = program.sounds.any? { |_, _, sound| sound.playing? && sound.volume > 0 }
    assert(audible == (mode == 'none'), "Wrong background behaviour for #{mode}, including radar, voice and heartbeat")
    covered = false
    gate.tick
    assert(step.volume.zero?, 'Return replayed an old suppressed step') unless mode == 'none'
    plays = step.plays
    program.gain = 0.5
    snapshot['fx'] = [[3, 'step', 0, 4, 4, nil]]
    now += 1
    audio.update(snapshot, viewer: 0, paused: false)
    gate.tick
    assert(step.plays == plays + 1 && (step.volume - original_step * 0.5).abs < 1e-6, 'Fresh step did not resume at current volume')
    assert(loops.any? { |sound| sound.playing? && sound.volume > 0 }, 'World loops did not resume')
    audio.update(snapshot, viewer: 0, paused: false)
    assert(step.plays == plays + 1, 'Return duplicated a past effect')
    puts "PASS background #{mode}: current/new sounds, weapon voice, heartbeat, loops, fresh return and gain"
  ensure
    audio.close
    gate.close
  end
  assert(program.sounds.all? { |_, _, sound| sound.closed }, 'Audio cleanup left a voice open')
  assert(audio.instance_variable_get(:@voice_loops).empty?, 'Audio cleanup retained voice metadata')
end
