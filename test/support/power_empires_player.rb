# frozen_string_literal: true
require_relative '../../lib/power_empires/campaign'
require_relative 'assertions'

# Plays through the public seat interface exclusively. Coordinates use the
# same bottom-origin notation that a player hears. No spawning, teleporting
# the army, setting stocks/HP, or calling a trigger in place of playing.
class PowerEmpiresPlayer
  include GameRoomTest::Assertions
  attr_reader :world,:seat
  def initialize(world,advance=nil)
    @world=world
    @seat=GameRoomPowerEmpires::Seat.new(world,0)
    @advance=advance || world.method(:step)
  end
  def square(name)
    (seat.height-Integer(name[1..]))*seat.width+name[0].downcase.ord-97
  end
  def rows(kind); seat.roster.select { |r| r[1]==kind && !r[4] }; end
  def ids(kind); rows(kind).map(&:first); end
  def until_true(max=1200)
    max.times { return if yield; break if world.outcome; @advance.call }
    assert(yield,"Unmet condition at tick #{world.tick}; result #{world.outcome.inspect}, forces #{seat.roster.map { |r| r[1] }.tally}, stock #{seat.summary}.")
  end
  def ticks(n); n.times { @advance.call unless world.outcome }; end
  def order(kind,units,target=nil)
    assert_equal(:ok,seat.order(kind,Array(units),target),"At tick #{world.tick}: #{kind} #{units.inspect} #{target.inspect}")
  end
  def go(units,dest,kind=:move)
    order(kind,units,square(dest))
    until_true { world.outcome==0 || seat.roster.any? { |r| Array(units).include?(r[0]) && r[2]==square(dest) } }
  end
  def spell(kind,caster,dest); order(:cast,caster,[kind,square(dest)]); end
  def build(kind,worker,dest)
    order(:build,worker,[kind,square(dest)])
    until_true { rows(kind).any? { |r| r[2]==square(dest) } }
  end
  def win(max=2000); until_true(max) { world.outcome==0 }; end
  def frontier
    worker=ids(:worker).fetch(0)
    order(:work,worker,[square('A1'),0])
    until_true { seat.summary[:gold]>=30 }
    order(:work,worker,[square('A1'),1])
    until_true { seat.summary[:wood]>=14 }
    build(:farm,worker,'B1')
    assert(world.outcome.nil?,'One farm must not complete both objectives')
    build(:barracks,worker,'A1')
    win
  end
end
