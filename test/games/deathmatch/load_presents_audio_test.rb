require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../support/deathmatch_audio'
require_relative '../../support/assertions'

include GameRoomTest::Assertions

module CountPresentDecode
  attr_accessor :decode_calls
  def decode(*)
    self.decode_calls = decode_calls.to_i + 1
    super
  end
end
GameRoomDeathmatch::Presents.singleton_class.prepend(CountPresentDecode)

class PresentSelectionProbe < GameRoomDeathmatch::Audio
  attr_reader :selections
  attr_accessor :test_profession
  def nearest_world(*)
    @selections = @selections.to_i + 1
    super
  end
  def listener_profession
    @test_profession
  end
end

def make_map(width = 100)
  GameRoomDeathmatch::Maps::Map.new(id: 'load_presents', name: 'Load presents', width: width, height: 100,
    tile_runs: [['1', width * 100]], doors: [], loot_header: '128', ambient: [], entities: [], warnings: [])
end

def selected(audio)
  audio.instance_variable_get(:@present_sounds).keys
end

map = make_map
pool = GameRoomDeathmatch::Presents.new(map)
pool.slots.each_with_index do |item, i|
  item.x, item.y, item.kind, item.weapon_id, item.active = i % 32 + 1, i / 32 + 1, 2, i % 13, true
end
now = 0.0
program = RadarProgramProbe.new
audio = PresentSelectionProbe.new(program, clock: -> { now })
audio.map = map
audio.load
state = {'p' => [[2.0, 2.0, 0.0, 100], [20.0, 2.0, 0.0, 100]], 'fx' => [], 'l' => pool.state}
audio.update(state, viewer: 0, paused: false)
choices = selected(audio)
assert(choices.size == 8, 'Not eight nearest voices')
decodes = GameRoomDeathmatch::Presents.decode_calls
selections = audio.selections
20.times { audio.update(state, viewer: 0, paused: false); audio.tick }
assert(GameRoomDeathmatch::Presents.decode_calls == decodes, 'Unchanged loot is decoded on every frame')
assert(audio.selections == selections, 'Unchanged listener/loot repeats nearest-voice search')
assert(selected(audio) == choices, 'Steady state changed tie order')
voices = audio.instance_variable_get(:@present_sounds).values.map(&:first)
now = GameRoomDeathmatch::WorldAudio::PRESENT_INTERVAL
audio.tick
assert(voices.all? { |sound| sound.plays == 1 }, 'Cache suppressed a timed pulse')
program.gain = 0.0
audio.tick
assert(voices.none?(&:playing?), 'Cache bypassed live sound gain')
program.gain = 1.0

state['p'][0][0] = 20.0
audio.update(state, viewer: 0, paused: false)
assert(selected(audio) != choices && audio.selections == selections + 1, 'Moving listener reused a stale nearest set')
pool.slots[selected(audio).first].active = false
state['l'].replace(pool.state)
audio.update(state, viewer: 0, paused: false)
assert(GameRoomDeathmatch::Presents.decode_calls == decodes + 1, 'In-place snapshot mutation was missed')

professions = GameRoomDeathmatch::Professions::IDS
audio.test_profession = +professions.first
professions.each do |profession|
  audio.test_profession.replace(profession)
  audio.update(state, viewer: 0, paused: false)
  entries = audio.instance_variable_get(:@present_entries)
  decoded = GameRoomDeathmatch::Presents.decode(state['l'], map)
  expected = decoded.map do |entry|
    next unless entry
    x, y, kind, weapon = entry
    next if kind == 2 && !GameRoomDeathmatch::Professions.allowed?(profession, weapon)
    [kind == 1 ? 'rtr_present_health_loop' : 'rtr_present_weapon_loop', x, y, weapon]
  end
  assert(entries == expected, "Profession #{profession} reused forbidden presents")
end

bad = state['l'].dup
state['l'].replace('!' * bad.length)
audio.update(state, viewer: 0, paused: false)
assert(selected(audio).empty?, 'Invalid changed state kept audible loot')
state['l'].replace(bad)
audio.update(state, viewer: 0, paused: false)
assert(!selected(audio).empty?, 'Valid state after invalid state stayed silent')
state.delete('l')
audio.update(state, viewer: 0, paused: false)
assert(selected(audio).empty?, 'Missing state kept voices')
state['l'] = bad
audio.update(state, viewer: 0, paused: false)
old = audio.instance_variable_get(:@present_entries)
audio.map = make_map(40)
audio.update(state, viewer: 0, paused: false)
assert(!audio.instance_variable_get(:@present_entries).equal?(old), 'Map change reused old decoded state')
audio.reset
audio.tick
assert(selected(audio).empty?, 'Reset resurrected stale voices')
audio.update(state, viewer: 1, paused: false)
assert(!selected(audio).empty?, 'New viewer failed to recover after reset')
audio.close
assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'Cache leaked or double-released voices')
puts 'PASS present decode/nearest cache, mutable input, profession, movement, pulse, gain and lifecycle'
