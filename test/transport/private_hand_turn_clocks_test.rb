require_relative '../support/private_card_games'
%w[domino mexican_train makao uno rummy scrabble].each { |name| require_relative "../../games/#{name}" }

users = %w[Alice Bob]
marker = {'publication_ref'=>{'author'=>'Alice','publication_key'=>'private-clock'},
  'schedule_id'=>'a'*64, 'match_id'=>'b'*64, 'leg'=>1}
games = [GameRoomGames::Domino, GameRoomGames::MexicanTrain, GameRoomGames::Makao,
  GameRoomGames::Uno, GameRoomGames::Rummy, GameRoomGames::Scrabble]
games.each do |klass|
  game = klass.new
  clock = ClockEventContract::ManualTime.new(Time.now.to_i)
  h = NativeRoomHarness.new(game: game, users: users, tournament: marker,
    options: game.default_options.merge('thinking_time'=>20, 'bot_delay'=>0), clock: clock)
  h.start
  runners = users.to_h { |name| [name, runner_for(h, name)] }
  begin
    24.times do
      break if h.replay('Alice').state[:phase] == :private_wait
      step(h, runners.fetch('Alice'), 'Alice')
    end
    assert(h.replay('Alice').state[:phase] == :private_wait, "#{game.id}: not waiting for the real recipients")
    clock.advance(23)
    16.times { PrivateCardGamesTest.tick(h, runners) }
    users.each do |viewer|
      opened = h.replay(viewer)
      assert(opened.current_player && opened.state[:turn_deadline] == clock.now + 20,
        "#{game.id}: delivery used the thinking time for #{viewer}")
    end
    next unless game.id == 'rummy'

    who = h.replay('Alice').current_player
    clock.advance(7)
    PrivateCardGamesTest.submit(h, runners, who, {'kind'=>'command', 'action'=>'draw', 'depth'=>0})
    users.each do |viewer|
      waiting = h.replay(viewer)
      assert(waiting.state[:phase] == :private_draw && waiting.state.dig(:private_pending_draw, :actor) == who)
      assert(game.surface_spec(waiting, viewer).items.first.label == 'Waiting for the draw to finish.' &&
        game.current_turn_shortcut_text(waiting, viewer) == 'Waiting for the draw to finish.',
        'One player drawing must not be announced as the whole table waiting for its initial hand')
    end
    clock.advance(16)
    6.times { PrivateCardGamesTest.tick(h, runners) }
    users.each do |viewer|
      current = h.replay(viewer)
      assert(current.current_player == who && current.state[:drawn] && current.state[:scores].values.all?(&:zero?))
      assert(current.state[:turn_deadline] - clock.now == 13, 'Only the sixteen seconds waiting for the draw are excluded')
    end
    ctx = -> { GameRoomGames::ActionContext.new(now: clock.now, server_random: true, table_owner: 'Alice') }
    clock.advance(12)
    assert(!game.automatic_action(h.replay(who), who, context: ctx.call), 'Must not expire a second early')
    clock.advance(1)
    assert(game.automatic_action(h.replay(who), who, context: ctx.call)&.fetch('action') == 'timeout',
      'The original thinking budget still expires at the precise boundary')
  ensure
    runners.each_value(&:close)
  end
end
puts 'PASS six private games: the initial hand gets the full clock; a Rummy draw excludes only its receipt wait'
