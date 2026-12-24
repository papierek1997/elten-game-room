require_relative '../../../lib/power_empires/journey'
require_relative '../../support/power_empires_player'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
j=GameRoomPowerEmpires::Journey
storage=Class.new do
  attr_accessor :fail
  attr_reader :doc,:writes
  def initialize; @doc={}; @writes=0; end
  def read_json(_path,default:); @doc.dup; end
  def update_json(_path,default:)
    raise IOError if fail
    copy=@doc.dup
    yield copy
    @writes+=1
    @doc=copy
  end
end.new
play=->(journey) do
  m=journey.start(0)
  PowerEmpiresPlayer.new(m.world).frontier
  assert_equal(0,m.world.outcome)
  m
end
one=j.new(storage,'Alice')
two=j.new(storage,'Bob')
assert_equal([0,:outpost],one.choices)
assert_raises(ArgumentError) { one.start(1) }
abandoned=one.start(0)
assert_raises(ArgumentError) { one.start(0) }
assert_equal(:abandoned,one.leave(abandoned))
assert_equal(0,storage.writes)
m=play.call(one)
assert_equal(:inactive,two.leave(m))
storage.fail=true
assert_equal(:unsaved_victory,one.leave(m))
assert_equal(:inactive,one.leave(m))
assert_equal(1,one.recommended)
assert(!one.save)
storage.fail=false
assert(one.save)
fresh=j.new(storage,'ALICE')
assert_equal([0,1,:outpost],fresh.choices)
assert_equal([0,:outpost],two.choices)
assert(fresh.completed?(0))
assert(!fresh.completed?(1))
assert_equal(:victory,fresh.leave(play.call(fresh)))
assert_equal(1,storage.writes,'Replaying a completed chapter should not write again')
assert_equal(:victory,two.leave(play.call(two)))
assert_equal(%w[alice bob],storage.doc.keys)
assert_equal(1,j.new(storage,'alice').recommended)
storage.doc['broken']='unreadable'
assert_raises(IOError) { j.new(storage,'broken') }
assert_equal(1,j.new(storage,'bob').recommended)
puts 'Power Empires: chapter access, cancellation, retries, actual victory and per-login persistence passed.'
