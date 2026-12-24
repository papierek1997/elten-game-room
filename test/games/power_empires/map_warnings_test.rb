# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/power_empires/map_editor'
require_relative '../../support/assertions'
singleton_class.prepend(GameRoomTest::Assertions)
include GameRoomPowerEmpires

def project(mission:false,paths:true)
  MapProject.build(name:'Warnings',width:3,height:1,mission:mission,paths:paths)
end

# Troops, walls and watchposts alone lose a skirmish on its first tick.
[['infantry',true],['farm',false],['watchpost',true]].each do |kind,warned|
  map=project
  map.players.each_with_index { |player,i| player['start']=i*2; player['base']=i==1 }
  map.cells[0]['army'].push([1,'infantry',5,100],[1,kind,1,100])
  assert_equal([],map.issues,kind)
  assert_equal(warned,map.route_warnings.include?([:no_settlement,0,1,nil]),kind)
  world=map.build_world(count:2); world.step
  assert_equal(warned,world.outcome==1,kind)
end

# A mission destination may be occupied from the start or cut off.
map=project(mission:true); map.players[0].merge!('start'=>0,'base'=>true)
map.data['goal']=0
assert_equal([[:goal_reached,0,1,nil]],map.route_warnings)
map.data['goal']=2
assert_equal([],map.route_warnings)
map=project(mission:true,paths:false); map.players[0].merge!('start'=>0,'base'=>true); map.data['goal']=2
assert_equal([[:closed_goal,2,1,nil]],map.route_warnings)

# The deposits menu of a selected area never touches the cursor's sector.
class AreaEditor
  include EditorActions
  public :edit_deposits
  attr_reader :at,:area,:asked
  def initialize(project,area,at,answers); @project,@area,@selection,@at,@answers,@asked=project,area,area,at,answers,[]; end
  def cell; @project.cells[@at]; end
  def resources; %w[Gold Timber Stone]; end
  def change; yield; end
  def choose(title,rows,*) = (@asked << [title,rows]; @answers.shift)
  def ask(*) = [0,75]
  def confirm(*) = true
end
[[0,[[[0,75]],[[0,75]],[[0,50]]]],[1,[[],[],[[0,50]]]]].each do |answer,expected|
  map=project
  map.set_terrain(2,'river'); map.cells[2]['nodes']=[[0,50]]
  editor=AreaEditor.new(map,[0,1],2,[answer])
  editor.edit_deposits
  assert_equal(expected,map.cells.map { |cell| cell['nodes'].map { |row| row.first(2) } })
end

# A taken name returns to the filled-in form.
editor=MapEditor.allocate
messages=[]
editor.define_singleton_method(:message) { |text| messages << text }
assert(editor.send(:name_taken?,'ŁĄKA',['Łąka']))
assert(!editor.send(:name_taken?,'Pole',['Łąka']))
assert_equal(['A project with that name already exists.'],messages)
puts 'Map warnings: settlements, mission destinations, area deposits and taken names passed.'
