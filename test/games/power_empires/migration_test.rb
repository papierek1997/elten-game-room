# frozen_string_literal: true
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/journey'
require_relative '../../../lib/power_empires/building_menu'
require_relative '../../../lib/game_room_preferences'
require_relative '../../../lib/recordings/prepared'
include GameRoomTest::Assertions

class MigrationStorage
  attr_reader :files
  def initialize
    @files={'sound-rts-campaign.json'=>{'alice'=>{'chapters'=>2,'outpost'=>false},'bob'=>{'chapters'=>1,'outpost'=>true}},
      'sound-rts-saved-missions.json'=>{'alice'=>{'1'=>{'seed'=>12}}},
      'sound_rts_presentation.json'=>{'group_building_orders'=>false}}
  end
  def read_json(path,default:); JSON.parse(JSON.generate(@files.fetch(path,default))); end
  def update_json(path,default:); @files[path]=yield read_json(path,default:default); end
end
storage=MigrationStorage.new
j=GameRoomPowerEmpires::Journey
alice=j.new(storage,'Alice')
assert_equal(2,alice.recommended)
assert_equal(1,j.new(storage,'Bob').recommended)
assert_equal(12,alice.checkpoint(1)['seed'])
alice.set_checkpoint(1,nil)
assert_equal(nil,j.new(storage,'Alice').checkpoint(1))
assert_equal(12,storage.files['sound-rts-saved-missions.json']['alice']['1']['seed'])
assert_equal(false,GameRoomPowerEmpires::PresentationSettings.new(storage).group_building_orders)
settings={'hrtf_games'=>[],'hrtf_known_games'=>['sound_rts'],'lobby_games'=>['sound_rts'],
  'table_presets'=>[{'game'=>'sound_rts','name'=>'My preset','options'=>{'map'=>'js5'}}]}
new_settings=GameRoomPreferences.normalize(settings,['power_empires'])
assert_equal([],new_settings['hrtf_games'])
assert_equal(['power_empires'],new_settings['lobby_games'])
assert_equal(['power_empires','My preset',{'map'=>'js5'}],new_settings['table_presets'][0].values_at('game','name','options'))
assert_equal('sound_rts',settings['table_presets'][0]['game'])
assert_equal(new_settings,GameRoomPreferences.normalize(new_settings,['power_empires']))

doc=GameRoomRecordings::Document
meta=doc.metadata(game:'sound_rts',game_name:'SoundRTS',players:['Test'],seat:0)
meta['title']='Custom recording'
value=doc.header(meta).merge('timeline'=>[{'t'=>0,'kind'=>'field','data'=>{'op'=>'start'}}])
prepared=GameRoomRecordings::Prepared.load(JSON.generate(value))
assert_equal(['power_empires','Power Empires','Custom recording'],prepared['metadata'].values_at('game','game_name','title'))
value['timeline'][0]['kind']='invalid'
assert_raises(GameRoomRecordings::Invalid) { GameRoomRecordings::Prepared.load(JSON.generate(value)) }
puts 'Progress, slots, preferences, table presets, audio and recording migration passed.'
