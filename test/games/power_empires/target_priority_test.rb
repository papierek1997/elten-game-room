# frozen_string_literal: true
require_relative '../../../lib/power_empires/world'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires; map=r::Terrain.new(3,1,types:[:plain]*3,passages:[[0,1],[1,2]])
w=r::World.new(map:map,starts:[0,2],deposits:{},garrisons:[{},{}],seed:15)
rng=Random.new(41)
kinds=[:infantry,:archer,:catapult,:cannon_tower]
shooters=kinds.map { |k| w.send(:create,0,k,1) }
foes=Array.new(42) { |i| w.send(:create,1,kinds[i%4],i%3) }
arms=w.instance_variable_get(:@weapons); menace=w.instance_variable_get(:@menace)
min_margin=w.send(:metres,0.35)
total=0
80.times do
  (shooters+foes).each { |v| v.plot=r::Terrain.point(rng.rand(-4..4)*10,rng.rand(-4..4)*10) }
  shooters.each do |u|
    its=arms.fetch(u.kind); sx,sy=u.plot.divmod(101); same=u.sector
    focus=rng.rand(3)==0 ? [:focus_fire,foes.last.sector,foes.last.kind,foes.last.id] : nil
    live=w.instance_variable_get(:@sites)
    visible=live.each_index.filter { |sq| w.visible?(0,sq) }.flat_map { |sq| live[sq].values }
    targets=visible.reject { |v| v.seat==0 || focus && v.id!=focus.last }
    choices=targets.filter_map do |v|
      next if (v.sector-same).abs>1 || (its.max<w.send(:metres,2) && v.sector!=same && !map.passable?(same,v.sector,0))
      xx,yy=v.plot.divmod(101); dx=(v.sector-same)*100+xx-sx; dy=yy-sy
      diff=w.send(:elevation,u,same)-w.send(:elevation,v,v.sector)
      hi=its.max+min_margin+(its.ballistic && diff>0 ? w.send(:metres,diff) : 0)
      d=dx*dx+dy*dy
      [d.between?(its.min**2,hi**2),v.sector==same,[-menace.fetch(v.kind),d,v.id],v,[dx,dy,d<its.min**2,v.id]]
    end
    winner=choices.select(&:first).min_by { |record| record[2] }
    expected=winner ? [winner[3].id,nil] : [nil,choices.select { |item| item[1] }.min_by { |item| item[2] }&.last]
    u.order=focus
    near=w.send(:contacts,0,0,same,its.air,{},focus)
    found,direction=w.send(:firing_solution,u,u,its,near,{})
    assert_equal(expected,[found&.id,direction])
    total+=1
  end
end
puts "#{total} firing and approach decisions matched exhaustive scoring, including combined forces and explicit targets."
