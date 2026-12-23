# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires

# The whole of JS11 with two computers: first the rival, then a neutral camp
# of 100 units, twenty of them dragons. Seed 19 used to stand still for good
# once the rival was gone. Every interval must show progress on the way.
game=pe::HostedMatch.new(match_id:'release',layout:'js11',seed:19,accounts:%w[A B],owner:'A',bots:{0=>:normal,1=>:normal})
world=game.world
camp=->{ world.instance_variable_get(:@owned)[2].values.map(&:kind).tally }
survivor=out_at=cleared_at=previous=old_halls=nil
halls_beside_camp=0
28_000.times do
  break if world.outcome
  game.step
  if !out_at && (0..1).any? { |s| game.seat(s).eliminated? }
    out_at=world.tick
    survivor=(0..1).find { |s| !game.seat(s).eliminated? }
    assert(world.neutral_stage?(survivor))
    assert(camp.call.values.sum>=80,'The camp was already beaten; the fixture proves nothing')
    old_halls=world.instance_variable_get(:@owned)[survivor].keys
  end
  next unless out_at
  cleared_at||=world.tick if camp.call.keys==[:dragon]
  if world.tick%16==0
    halls_beside_camp+=world.instance_variable_get(:@owned)[survivor].values.count do |u|
      u.kind==:hall && !old_halls.include?(u.id) && world.map.distance(u.sector,112)<3
    end
  end
  next unless world.tick%4000==0
  position=[camp.call,game.seat(survivor).summary.values_at(:gold,:wood),game.seat(survivor).roster.map { |u| u[1] }.tally]
  assert(position!=previous,"No progress in 4,000 ticks before #{world.tick}")
  previous=position
end
assert(out_at,'The contest between the players stalled')
assert(cleared_at,'Catapults never cleared the ground troops')
assert_equal(0,halls_beside_camp,'A town hall went up under the fire of the camp')
assert_equal(survivor,world.outcome,"No winner by #{world.tick}; camp: #{camp.call}")
puts "Neutral stronghold: rival out at #{out_at}, camp cleared at #{cleared_at}, won at #{world.tick}."
