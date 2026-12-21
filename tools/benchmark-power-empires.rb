# frozen_string_literal: true
require 'json'
require_relative '../lib/power_empires/scenarios'
require_relative '../lib/power_empires/world'

# Local benchmark; uses real movement, visibility and combat on normal world
# ticks. Do not time an empty world after it has finished. No hard CI timing
# threshold; machine load and the Ruby build affect the numbers.
config = GameRoomPowerEmpires::Scenarios.skirmish(:crossroads, 8)
map = config[:map]
clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond) }
def timing(data)
  sorted = data.sort
  [50,95,100].to_h { |p| [p, sorted[(sorted.size*p/100.0).ceil-1].round(3)] }
end
results = [32,128,256].map do |size|
  world = GameRoomPowerEmpires::World.new(**config, garrisons: Array.new(8) { {infantry: size*3/4, archer: size/4} })
  ticks, commands, sizes = [], [], []
  target = map.locate(map.width/2,map.height/2)
  8.times do |seat|
    world.owned(seat).reject { |_,k,_| k == :hall }.map(&:first).each_slice(64).with_index do |ids, part|
      before = clock.call
      raise 'Order rejected' unless world.command(seat,part+1,:move,ids,target) == :ok
      commands << clock.call-before
    end
  end
  # Individual movement now takes real game time. The trip to the centre
  # is not the crowded battle and must not consume its measurement window.
  count=-> { 8.times.sum { |seat| world.owned(seat).count { |_,kind,_| GameRoomPowerEmpires::World::TROOPS.key?(kind) } } }
  march=[]
  while march.size<2000
    before=clock.call
    world.step
    march<<clock.call-before
    break if march.size%4==0 && count.call<size*8
  end
  raise 'Armies did not meet' unless count.call<size*8
  100.times do |index|
    before = clock.call
    world.step
    ticks << clock.call-before
    sizes << count.call if index % 20 == 19
    break if world.outcome
  end
  raise 'No combat resolved' unless sizes.last < size*8
  {initial_troops:size*8,march_ticks:march.size,march_ms:timing(march),clock_ticks:ticks.size,
   troops_every_20_ticks:sizes,step_ms:timing(ticks),order_ms:timing(commands)}
end
puts JSON.pretty_generate(results)
