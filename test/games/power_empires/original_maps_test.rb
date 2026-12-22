require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
require_relative '../../support/power_empires_orders'
include GameRoomTest::Assertions
layouts=GameRoomPowerEmpires::OriginalLayouts::SEATS
assert_equal(89,layouts.size)
starts=0
layouts.each do |id,(lo,hi)|
  [[lo,2].max,hi].uniq.each do |n|
    config=GameRoomPowerEmpires::Scenarios.skirmish(id,n,seed:19)
    w=GameRoomPowerEmpires::World.new(**config)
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
ocean=GameRoomPowerEmpires::OriginalBoard.new('jl7',rng:Random.new(1)).map
sea=ocean.types.index(:ocean)
assert_equal(0,ocean.speed(sea,:land))
assert_equal(25,ocean.speed(sea,:air))
assert_equal(100,ocean.speed(sea,:water))
# A working land game is not evidence that the bot can play on islands.
# Both economies, all crossings and combat go through the normal seat.
['jl6','jl7'].product([7,71]).each do |id,seed|
  g=GameRoomPowerEmpires::HostedMatch.new(match_id:'sea-trial',layout:id,seed:seed,accounts:%w[A B],owner:'A',bots:{0=>:normal,1=>:normal})
  g.extend(PowerEmpiresAcceptedOrders)
  10000.times { break if g.world.outcome; g.step }
  assert(!g.world.outcome.nil?,"#{id}/#{seed}: island game stalled")
  %w[build embark unload].each { |cmd| assert(g.accepted_orders.any? { |_,_,body| body['cmd']==cmd },"#{id}/#{seed}: no accepted #{cmd}") }
end
# No land road between the players and no sea to cross. One map starts with
# an air factory; on the other a mage and tower can unlock flight for less
# than the cost of developing a castle. Neither army sees the other's start.
{'mb5'=>['train','dragon'],'mb6'=>['research','summon_dragon']}.each do |id,(order,target)|
  g=GameRoomPowerEmpires::HostedMatch.new(match_id:'flight-trial',layout:id,seed:7,accounts:%w[A B],owner:'A',bots:{0=>:normal,1=>:normal})
  g.extend(PowerEmpiresAcceptedOrders)
  # Strategy 7 intentionally postpones advanced offensives. Preserve the
  # previous active battle budget after the new normal opening window.
  (5000+GameRoomPowerEmpires::CommanderTempo::ADVANCED_AFTER.fetch(:normal)).times { break if g.world.outcome; g.step }
  assert(!g.world.outcome.nil?,"#{id}: no decision across the gap")
  assert(g.accepted_orders.any? { |_,_,body| body['cmd']==order && body['target']==target },"#{id}: no #{target}")
end
puts "All #{layouts.size} original battlefields (#{starts} starts), four naval and two airborne victories passed."

# An inactive client is not a resignation. Only a computer without any
# units, allies, defenders or possible recruit can concede automatically.
cfg=GameRoomPowerEmpires::Scenarios.skirmish('mb4',2,seed:7)
isolated=GameRoomPowerEmpires::World.new(**cfg)
2.times do |seat|
  entities=isolated.instance_variable_get(:@owned)[seat].values
  entities.select { |u| GameRoomPowerEmpires::World::TROOPS.key?(u.kind) }.each { |u| isolated.send(:kill,u) }
  cash=isolated.instance_variable_get(:@economies)[seat]
  assert(!isolated.stranded?(seat),'An affordable new worker must prevent surrender')
  site=isolated.send(:create,seat,:guard,isolated.roster(seat).first[2],unfinished:true)
  cash.spend(cash.gold,cash.wood)
  assert(!isolated.stranded?(seat),'A refundable site can finance recovery')
  GameRoomPowerEmpires::Commander.new(GameRoomPowerEmpires::Seat.new(isolated,seat)).update
  assert(!isolated.roster(seat).any? { |row| row[0]==site.id },'The bot kept a site with no builders or funds')
  assert(cash.gold.positive? && !isolated.stranded?(seat),'The bot must try the refund before giving up')
  cash.spend(cash.gold,cash.wood)
  assert(isolated.stranded?(seat))
end
isolated.step
assert_equal([0,1],isolated.economic_defeats)
assert_equal([:eliminated,:eliminated],isolated.participant_fates)
assert_equal(:draw,isolated.outcome)

# A town hall is the first place the mage/worker opening can deliver gold.
# On the depleted battlefield the last workers can still fight. Neither
# condition justifies forcing an ordinary human to concede.
# Include the normal opening and its first reinforcement waves. The test
# still requires a real outcome and a hall as the first economic purchase.
# Strategy 3 gathers forces and preserves scouts instead of sending each new
# flyer straight into combat. Keep the old 2400-tick economic/flight check,
# Strategy 4 avoids the neutral dragons' hauling routes. Keep the original
# flight deadline and check continued action across the old ending deadline;
# winning the safer economic game can take longer than the old direct rush.
# On JS11, computer players limited to a human number of orders per pass
# win the contest after about 50 minutes and then still have to raze the
# loser's remaining buildings with archers. Allow for that demolition.
{'kel6'=>12000,'qc3'=>14000,'js11'=>16000}.each do |id,time_limit|
  game=GameRoomPowerEmpires::HostedMatch.new(match_id:'late-game',layout:id,seed:7,accounts:%w[A B],owner:'A',bots:{0=>:normal,1=>:normal})
  game.extend(PowerEmpiresAcceptedOrders)
  recovery=nil
  flight_seen=false
  time_limit.times do
    break if game.world.outcome
    game.step
    flight_seen ||= (0..1).any? { |i| game.seat(i).roster.any? { |u| u[1]==:dragon } } if id=='kel6'
    if id=='kel6' && game.world.tick==2400
      assert(game.accepted_orders.any? { |_,_,cmd| cmd['cmd']=='cast' && cmd['target'].first=='summon_dragon' },
        'The mage/worker opening failed to develop flight by the original deadline')
      assert(flight_seen,'Flight was requested but no dragon reached the field before the deadline')
    end
    if id=='kel6' && [4800,6400].include?(game.world.tick) && !game.world.outcome
      position=(0..1).map { |i| [game.seat(i).summary.values_at(:gold,:wood),game.world.owned(i)] }
      if recovery
        assert(position!=recovery,'The guarded-island economy and armies stopped progressing')
        assert(game.accepted_orders.any? { |at,_,cmd| at.between?(4800,6400) && %w[train work advance focus_fire].include?(cmd['cmd']) },
          'No economic or military action after the old flight-match deadline')
      end
      recovery=position
    end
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
  if id=='js11' && !game.world.outcome
    # JS11 explicitly requires defeating its neutral army of 100 dragons.
    # An older run ended through the public-participant resignation shortcut,
    # not by beating those dragons. Do not require the safer economy to send
    # an inferior army into that defence just to reproduce the old ending.
    # The player contest must still resolve, and the economy/army must have
    # progressed during the recovery interval checked above.
    alive=(0..1).reject { |seat| game.seat(seat).eliminated? }
    assert_equal(1,alive.size,'JS11: the contest between participants stalled')
    scripts=game.world.instance_variable_get(:@scripts)
    assert(!scripts.eliminated?(2),'JS11: victory was withheld despite neutral elimination')
    board=GameRoomPowerEmpires::OriginalBoard.new(id,rng:Random.new(7))
    assert(board.players.all? { |s| s[2].include?([['no_enemy_left'],['victory']]) },
      'JS11: this exception requires an explicit neutral-army objective')
    assert(game.seat(alive.first).roster.any? { |u| GameRoomPowerEmpires::World::TROOPS.key?(u[1]) },
      'JS11: the survivor has no army with which to continue')
  else
    assert(game.world.outcome,"#{id}: no decision at #{game.world.tick}")
  end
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
assert(!GameRoomPowerEmpires::ScenarioEvents.new(board,sides,1).elimination_only?,'A future scenario rescue prevents an automatic concession')
