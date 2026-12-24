# frozen_string_literal: true
require 'json'
require_relative '../../../lib/power_empires/journey'
require_relative '../../../lib/power_empires/project_board'
require_relative '../../support/assertions'
require_relative '../../support/temporary_directory'
include GameRoomTest::Assertions
include GameRoomPowerEmpires

# Real files with the host's contract: a missing file and one that cannot be
# parsed both yield the default, and update_json then writes the result back.
class DamagedFileHost
  def initialize(dir); @dir=dir; end
  def data_path(name); File.join(@dir,name); end
  def read_json(name,default:)
    JSON.parse(File.binread(data_path(name)))
  rescue StandardError
    default
  end
  def update_json(name,default:)
    root=read_json(name,default:JSON.parse(JSON.generate(default)))
    yield root
    File.binwrite(data_path(name),JSON.generate(root))
    root
  end
end

def unreadable
  yield
  false
rescue IOError
  true
end

damage={
  'cut'=>->(bytes) { bytes[0...-1] },
  'zeros'=>->(bytes) { "\0"*bytes.bytesize },
  'byte order mark'=>->(bytes) { "\xEF\xBB\xBF".b+bytes },
  'empty'=>->(_bytes) { '' },
  'JSON null'=>->(_bytes) { 'null' },
  'list'=>->(_bytes) { '[]' }
}

GameRoomTest::TemporaryDirectory.create('pe-damaged') do |dir|
  host=DamagedFileHost.new(dir)
  alice,bob=ProjectLibrary.new(host,'Alice'),ProjectLibrary.new(host,'Bob')
  assert_equal({},alice.projects)
  first=MapProject.build(name:'First',width:3,height:3)
  other=MapProject.build(name:'Second',width:3,height:3)
  assert(alice.save(first) && bob.save(other))
  assert_equal([['First'],['Second']],[alice.projects.keys,bob.projects.keys])
  path=host.data_path(ProjectLibrary::FILE)
  sound=File.binread(path)
  damage.each do |name,change|
    broken=change.call(sound)
    File.binwrite(path,broken)
    assert(unreadable { alice.projects },"projects #{name}")
    assert(unreadable { alice.save(other) },"save #{name}")
    assert_equal(broken.b,File.binread(path))
  end
  File.binwrite(path,sound)
  assert(alice.save(other))
  assert_equal([['First','Second'],['Second']],[alice.projects.keys,bob.projects.keys])

  progress=host.data_path(Journey::FILE)
  File.binwrite(progress,JSON.generate('alice'=>{'chapters'=>4,'outpost'=>true},'bob'=>{'chapters'=>2,'outpost'=>false}))
  journey=Journey.new(host,'Alice')
  assert_equal(4,journey.recommended)
  saved=host.data_path(Journey::SLOTS)
  journey.set_checkpoint(2,{'seed'=>1})
  assert_equal({'seed'=>1},journey.checkpoint(2))
  slots=File.binread(saved)
  damage.each do |name,change|
    broken=change.call(slots)
    File.binwrite(saved,broken)
    journey.start(0)
    assert_equal(false,journey.save_mission)
    journey.leave(journey.mission)
    assert(unreadable { journey.checkpoint(2) },"mission #{name}")
    assert_equal(broken.b,File.binread(saved))
  end
  # Valid JSON with a wrong entry is somebody's data too.
  ['text',nil,false,[]].each do |invalid|
    original=JSON.generate('bob'=>{'0'=>{'seed'=>2}},'alice'=>invalid)
    File.binwrite(saved,original)
    journey.start(0)
    assert_equal(false,journey.save_mission,'Malformed mission list must not be overwritten')
    journey.leave(journey.mission)
    assert_equal(original,File.binread(saved))
  end
  damage.each do |name,change|
    broken=change.call(File.binread(progress))
    good=File.binread(progress)
    File.binwrite(progress,broken)
    assert(unreadable { Journey.new(host,'Alice') },"campaign #{name}")
    assert_equal(broken.b,File.binread(progress))
    File.binwrite(progress,good)
  end
end
puts 'Damaged Power Empires files: projects, campaign progress and saved missions report the damage and are never replaced.'
