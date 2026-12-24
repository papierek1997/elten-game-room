# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
map=r::Terrain.new(5,1,types:[:plain]*5,passages:[[0,1],[1,2],[2,3],[3,4]])
w=r::World.new(map:map,starts:[0,4],deposits:{})
w.send(:sight_spell,0,2,1)
2.times {w.step}
assert_equal(:remembered,w.survey(0,2)[:visibility])
w.send(:sight_spell,0,4,100)
gate=w.send(:create,1,:massive_gate,3,exit_to:2)
left=w.survey(0,2)
right=w.survey(0,3)
assert_equal(false,left[:exits].find { |to,*_|to==3 }.last)
assert_equal(false,right[:exits].find { |to,*_|to==2 }.last)
assert(left[:fresh_exits].include?(3),'Visible destination did not refresh its boundary')
assert_equal(nil,left[:counts],'Fresh passage observation exposed hidden armies')
seat=r::Seat.new(w,0)
field=r::Playfield.new(seat,announce:->(*){},choose:->(*){},objective:->{''},confirm:->(*){true})
view=field.instance_variable_get(:@view);view.goto(3)
objects=field.send(:objects_here)
assert(objects.any? { |id,text|id==[:exit,2] && text=='Passage to C1 is blocked, West' },objects.inspect)
description=objects.find { |id,_|id==[:entity,gate.id,1,:massive_gate] }&.last
assert(description&.include?('West'),description.inspect)
w.send(:kill,gate)
assert_equal(true,w.survey(0,2)[:exits].find { |to,*_|to==3 }.last,'Destroyed visible gate remained blocked from the remembered end')

# Once neither end is observed, a new enemy wall must not leak through fog.
100.times {w.step}
assert_equal(:remembered,w.survey(0,3)[:visibility])
w.send(:create,1,:wall,3,exit_to:2)
assert(!w.survey(0,2)[:fresh_exits].include?(3),'Hidden construction refreshed a boundary')
puts 'Passages: fresh observations from either end, closed exits in Tab, direction, destruction and hidden construction.'
