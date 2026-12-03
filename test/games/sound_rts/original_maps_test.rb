require_relative '../../../lib/sound_rts/hosted_match'
require_relative '../../support/assertions'
require_relative '../../support/sound_rts_orders'
include GameRoomTest::Assertions
layouts=GameRoomRTS::OriginalLayouts::SEATS
assert_equal(89,layouts.size)
starts=0
layouts.each do |id,(lo,hi)|
  [[lo,2].max,hi].uniq.each do |n|
    config=GameRoomRTS::Scenarios.skirmish(id,n,seed:19)
    w=GameRoomRTS::World.new(**config)
    assert_equal(n,w.seats)
    w.step
    n.times do |i|
      assert(w.roster(i).any?, "#{id}: missing army #{i}")
      here=w.roster(i).first[2]
      assert_equal(:visible,w.survey(i,here)[:visibility])
    end
    starts+=1
  end
end
ocean=GameRoomRTS::OriginalBoard.new('jl7').map
sea=ocean.types.index(:ocean)
assert_equal(0,ocean.speed(sea,:land))
assert_equal(25,ocean.speed(sea,:air))
assert_equal(100,ocean.speed(sea,:water))
# A working land game is not evidence that the bot can play on islands.
# Both economies, all crossings and combat go through the normal seat.
['jl6','jl7'].product([7,71]).each do |id,seed|
  g=GameRoomRTS::HostedMatch.new(match_id:'sea-trial',layout:id,seed:seed,accounts:%w[A B],owner:'A',bots:{0=>:normal,1=>:normal})
  g.extend(SoundRTSAcceptedOrders)
  10000.times { break if g.world.outcome; g.step }
  assert(!g.world.outcome.nil?,"#{id}/#{seed}: island game stalled")
  %w[build embark unload].each { |cmd| assert(g.accepted_orders.any? { |_,_,body| body['cmd']==cmd },"#{id}/#{seed}: no accepted #{cmd}") }
end
# No land road between the players and no sea to cross. One map starts with
# an air factory; on the other a mage and tower can unlock flight for less
# than the cost of developing a castle. Neither army sees the other's start.
{'mb5'=>['train','dragon'],'mb6'=>['research','summon_dragon']}.each do |id,(order,target)|
  g=GameRoomRTS::HostedMatch.new(match_id:'flight-trial',layout:id,seed:7,accounts:%w[A B],owner:'A',bots:{0=>:normal,1=>:normal})
  g.extend(SoundRTSAcceptedOrders)
  5000.times { break if g.world.outcome; g.step }
  assert(!g.world.outcome.nil?,"#{id}: no decision across the gap")
  assert(g.accepted_orders.any? { |_,_,body| body['cmd']==order && body['target']==target },"#{id}: no #{target}")
end
puts "All #{layouts.size} original battlefields (#{starts} starts), four naval and two airborne victories passed."

# An inactive client is not a resignation. Only a computer without any
# units, allies, defenders or possible recruit can concede automatically.
cfg=GameRoomRTS::Scenarios.skirmish('mb4',2,seed:7)
isolated=GameRoomRTS::World.new(**cfg)
2.times do |seat|
  entities=isolated.instance_variable_get(:@owned)[seat].values
  entities.select { |u| GameRoomRTS::World::TROOPS.key?(u.kind) }.each { |u| isolated.send(:kill,u) }
  cash=isolated.instance_variable_get(:@economies)[seat]
  assert(!isolated.stranded?(seat),'An affordable new worker must prevent surrender')
  site=isolated.send(:create,seat,:guard,isolated.roster(seat).first[2],unfinished:true)
  cash.spend(cash.gold,cash.wood)
  assert(!isolated.stranded?(seat),'A refundable site can finance recovery')
  GameRoomRTS::Commander.new(GameRoomRTS::Seat.new(isolated,seat)).update
  assert(!isolated.roster(seat).any? { |row| row[0]==site.id },'The bot kept a site with no builders or funds')
  assert(cash.gold.positive? && !isolated.stranded?(seat),'The bot must try the refund before giving up')
  cash.spend(cash.gold,cash.wood)
  assert(isolated.stranded?(seat))
end
isolated.step
assert(isolated.outcome.nil?,'Players have not chosen to give up')
2.times { |i| GameRoomRTS::Commander.new(GameRoomRTS::Seat.new(isolated,i)).update }
isolated.step
assert_equal(:draw,isolated.outcome)

# A town hall is the first place the mage/worker opening can deliver gold.
# On the depleted battlefield the last workers can still fight. Neither
# condition justifies forcing an ordinary human to concede.
# Include the normal opening and its first reinforcement waves. The test
# still requires a real outcome and a hall as the first economic purchase.
{'kel6'=>2400,'qc3'=>14000,'js11'=>48000}.each do |id,time_limit|
  game=GameRoomRTS::HostedMatch.new(match_id:'late-game',layout:id,seed:7,accounts:%w[A B],owner:'A',bots:{0=>:normal,1=>:normal})
  game.extend(SoundRTSAcceptedOrders)
  recovery=nil
  time_limit.times do
    break if game.world.outcome
    game.step
    # A refund can keep a side alive against the neutral army on JS11.
    # Retain the old deadline as a progress check: waiting longer must
    # never let the formerly immobile, bankrupt side pass unnoticed.
    if id=='js11' && [8000,12000].include?(game.world.tick) && !game.world.outcome
      position=(0..1).map { |i| [game.seat(i).summary.values_at(:gold,:wood),game.world.owned(i)] }
      if recovery
        assert(position!=recovery,'Neither army nor economy changed during 4,000 ticks')
        assert(game.accepted_orders.any? { |at,_,cmd| at.between?(8000,12000) && %w[train work advance].include?(cmd['cmd']) },
          'No recruitment, gathering or advance during recovery')
      end
      recovery=position
    end
  end
  raise "#{id}: no decision at #{game.world.tick}" unless game.world.outcome
  if id=='kel6'
    %w[A B].each do |seat|
      choice=game.accepted_orders.find { |_,player,cmd| player==seat && %w[build research].include?(cmd['cmd']) }&.last
      assert(choice,"#{id}: #{seat} made no economic purchase")
      assert_equal(['build','hall'],[choice['cmd'],choice['target'].first])
    end
  end
end
board=Struct.new(:id,:players,:neutrals,:timer).new('rescue',[],[],1)
sides=[[nil,nil,[[['timer','100'],['add_units','a1','peasant']]]]]
board.players=sides
assert(!GameRoomRTS::ScenarioEvents.new(board,sides,1).elimination_only?,'A future scenario rescue prevents an automatic concession')
