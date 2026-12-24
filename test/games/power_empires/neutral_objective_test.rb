# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires

# JS11 and SG2 demand the defeat of every enemy, neutral armies included.
# A rival who surrenders and one who is destroyed leave the same battle.
start=->(layout,accounts: %w[A B],teams:nil) do
  g=pe::HostedMatch.new(match_id:'neutral-goal',layout:layout,seed:19,accounts:accounts,owner:'A',teams:teams)
  25.times { g.step }
  g
end
wipe=->(w,seat) { w.instance_variable_get(:@owned)[seat].values.each { |u| w.send(:kill,u,killer:0) } }
neutrals=->(g) { g.world.player_count...g.world.player_count+pe::OriginalBoard.new(g.instance_variable_get(:@params)[1],rng:Random.new(19)).neutrals.size }
%w[js11 sg2].each do |layout|
  %i[surrender elimination].each do |fate|
    g=start.(layout); w=g.world
    assert(!w.neutral_stage?(0),"#{layout}: neutral stage while a rival lives")
    fate==:surrender ? assert_equal(:ok,g.seat(1).order(:resign,[])) : wipe.(w,1)
    40.times { g.step }
    assert(g.seat(1).eliminated?)
    assert_equal(nil,w.outcome,"#{layout}: won by #{fate} with the neutral army standing")
    assert(w.neutral_stage?(0))
    neutrals.(g).each { |seat| wipe.(w,seat) }
    3.times { g.step }
    assert_equal(0,w.outcome,"#{layout}: no victory after #{fate} and the neutral defeat")
  end
  # The other way round: with the neutral army gone a surrender ends it at once.
  g=start.(layout); w=g.world
  neutrals.(g).each { |seat| wipe.(w,seat) }
  3.times { g.step }
  assert_equal(nil,w.outcome)
  assert_equal(:ok,g.seat(1).order(:resign,[])); g.step
  assert_equal(0,w.outcome)
  assert_equal([1],w.victory_surrenders)
end
# Everybody surrendering is a draw, and allies share the goal.
g=start.('js11'); 2.times { |s| g.seat(s).order(:resign,[]) }; g.step
assert_equal(:draw,g.world.outcome)
g=start.('js11',accounts:%w[A B C],teams:[0,0,1])
g.seat(2).order(:resign,[]); 5.times { g.step }
assert_equal(nil,g.world.outcome)
assert(g.world.neutral_stage?(0) && g.world.neutral_stage?(1))
# Ordinary maps still end with the surrender.
g=start.(:crossroads); g.seat(1).order(:resign,[]); g.step
assert_equal(0,g.world.outcome)
puts 'Neutral objective: surrender and elimination leave the same battle.'
