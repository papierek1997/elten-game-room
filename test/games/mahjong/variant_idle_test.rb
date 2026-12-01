require_relative '../../support/session_runner'
require_relative '../../../games/mahjong'

{'solitaire'=>1, 'hong_kong'=>4, 'riichi'=>3, 'mcr'=>4}.each do |variant,seats|
  game = GameRoomGames::Mahjong.new
  raise 'Invalid setup value bypassed normalization' unless game.options_from_json('{"variant":"missing"}').fetch('variant') == 'solitaire'
  players = %w[Alice Bob Carol Dave].first(seats)
  opts = game.default_options.merge('variant'=>variant, 'riichi_seats'=>'3', 'bot_delay'=>0)
  harness = NativeRoomHarness.new(game:game, users:players, options:opts)
  harness.start
  runner = runner_for(harness)
  begin
    ctx = runner.instance_variable_get(:@context_template)
    ctx.random_source = GameRoomRandom::SeededSource.new(137)
    step(harness,runner,count:3)
    before = harness.events('Alice').map { |row| row.fetch('__id') }
    replay = harness.replay('Alice')
    direct = variant == 'solitaire' ? GameRoomGames::Mahjong::Solitaire.new : GameRoomGames::Mahjong::Table.new
    raise 'Different legal moves from selected variant' unless game.legal_actions(replay,'Alice') == direct.legal_actions(replay,'Alice')
    raise 'Different automatic action' unless game.automatic_action(replay,'Alice',context:ctx) == direct.automatic_action(replay,'Alice',context:ctx)
    builds = 0
    tracer = TracePoint.new(:call) { |e| builds+=1 if e.defined_class==GameRoomGames::MahjongOptions && e.method_id==:option_definitions }
    tracer.enable { step(harness,runner,count:20) }
    raise "#{variant}: #{builds} setup option lists built while waiting for input" unless builds.zero?
    raise 'A waiting turn advanced' unless before == harness.events('Alice').map { |row| row.fetch('__id') }
  ensure
    runner.close
  end
end
puts 'PASS four Mahjong profiles: idle runner keeps the same legal play without reconstructing setup controls'
