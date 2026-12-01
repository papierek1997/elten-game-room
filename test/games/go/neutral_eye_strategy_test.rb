require_relative '../../support/binary_rule_dictionary'

game = GameRoomGames::Go.new
players = %w[Alice Bob]
corners = [[1,0], [3,0], [0,1], [1,1], [2,1], [3,1]]
point = ->(x,y) { {'kind'=>'grid','action'=>'select','x'=>x,'y'=>y} }
cmd = ->(name) { {'kind'=>'command','action'=>name} }
%w[area territory].each do |variant|
  [[0,0,'resume'], [1,0,'resume'], [4,4,'accept']].each do |x,y,expected|
    env = GameRoomSimulation::Environment.new_game(game:game, players:players,
      options:{'size'=>'9','komi'=>'0','variant'=>variant})
    move = ->(selection, actor) { raise 'Illegal setup' unless env.step(selection, actor:actor) == :ok }
    corners.each { |cx,cy| move.call(point.call(cx,cy),'Alice'); move.call(point.call(8-cx,8-cy),'Bob') }
    players.each { |actor| move.call(cmd.call('pass'),actor) }
    move.call(cmd.call('accept'),'Alice')
    move.call(point.call(x,y),'Bob')
    replay = env.replay
    before = Marshal.dump(replay)
    chosen = GameRoomBots.choose(game.bot_strategy, actions:env.legal_actions, actor:'Alice', game:game,
      replay:replay, context:env.context, random_source:GameRoomRandom::SeededSource.new(3))
    raise "Accepted the wrong score: #{variant}, #{x},#{y}" unless chosen['action'] == expected
    raise 'Review altered the board' unless Marshal.dump(replay) == before
    move.call(chosen,'Alice')
    if expected == 'accept'
      move.call(cmd.call('accept'),'Bob')
      raise unless env.replay.finished? && env.replay.draw
    else
      raise unless env.replay.state[:phase] == :playing && !env.replay.finished?
    end
  end
end
puts 'PASS Go scoring review: two proven eyes, a marked living group and genuine neutral territory in both scoring variants'
