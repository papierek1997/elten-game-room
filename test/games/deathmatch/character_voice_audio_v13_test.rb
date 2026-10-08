require_relative '../../support/ui'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'

def assert(value, message); raise message unless value; end
voices = GameRoomDeathmatch::CharacterVoices
voices::BY_PROFESSION.each do |profession, ids|
  ids.each do |id|
    [0, 1, nil].each do |viewer|
      program = RadarProgramProbe.new
      audio = GameRoomDeathmatch::Audio.new(program)
      audio.professions = [profession, profession]
      audio.character_voices = [id, ids.first]
      audio.load
      snapshot = {'p' => [[9, 5, 0, 100, 12, 0, 0, 0, 0, 0], [5, 5, 0, 100, 12, 0, 0, 0, 0, 0]], 'fx' => [], 'k' => 0}
      %w[hit hit hit arrow_damage arrow_damage arrow_damage death death knife_hit].each_with_index do |kind, index|
        number = index + 1
        snapshot['fx'] = [[number, kind, 0, 9, 5, 1]]
        snapshot['p'][0][3] = kind == 'death' ? 0 : 100
        audio.update(snapshot, viewer: viewer, paused: false)
        asset = kind == 'knife_hit' ? GameRoomDeathmatch::Professions::SOUNDS[:throwing_knife_hit] : voices.asset(profession, id, kind, number)
        sound = program.sounds.reverse.find { |name, _, handle| name == asset && handle.playing? }&.last
        assert(sound && sound.volume > 0, "Missing #{kind} for #{profession}/#{id}/#{viewer.inspect}")
        assert(sound.pan > 0, 'Remote victim voice is not positioned at the victim') if viewer == 1
        assert(sound.pan == 0, 'Own victim voice is not centered') if viewer == 0
        plays = program.sounds.sum { |_, _, handle| handle.plays }
        audio.update(snapshot, viewer: viewer, paused: false)
        assert(program.sounds.sum { |_, _, handle| handle.plays } == plays, 'Repeated snapshot duplicated voice')
        if kind == 'death'
          audio.silence(preserve_death: true)
          assert(sound.playing? == (viewer == 0), 'Own-death preservation depends on legacy asset name')
        end
      end
      audio.close
      assert(program.sounds.all? { |_, _, sound| sound.closed }, 'Closing leaks voice handles')
    end
  end
end
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.professions = %w[berserker soldier]
audio.character_voices = ['../bad', nil]
audio.load
snapshot = {'p' => [[5, 5, 0, 100, 12, 0, 0, 0, 0, 0], [9, 5, 0, 100, 12, 0, 0, 0, 0, 0]],
  'fx' => [[3, 'hit', 0, 5, 5, 1]], 'k' => 0}
audio.update(snapshot, viewer: 0, paused: false)
assert(program.sounds.any? { |name, _, sound| name == voices.asset('berserker', nil, 'hit', 3) && sound.playing? }, 'Unknown voice did not fall back to profession default')
audio.close
puts 'PASS all ten voices: three pains/two deaths, victim mapping, arrows, unchanged knife hit, own/remote/observer mix, deduplication and death-tail cleanup'
