require_relative '../support/dealt_card_games'
require_relative '../../lib/game_simulation'
include GameRoomTest::Assertions

# Count actual history preparations: an early return inside the search itself
# is too late if the caller has already scanned the public deal.
forecast_scans = 0
probe = Module.new do
  define_method(:public_plays) do |*args, **kwargs|
    forecast_scans += 1
    super(*args, **kwargs)
  end
end
GameRoomTrickForecast.singleton_class.prepend(probe)

%w[hearts jass belote french_tarot].each do |id|
  game = GameRoomGames::CATALOG.build(id)
  env = GameRoomSimulation::Environment.new_game(game: game, players: %w[Alice Bob Carol Dave], seed: 307)
  random = GameRoomRandom::SeededSource.new(91)
  game.define_singleton_method(:automatic_action) do |replay, actor, context: nil|
    replay.state[:phase] == :round_complete ? nil : super(replay, actor, context: context)
  end
  identity = env.replay
  checks = 0
  scoring = false
  enumerations = 0
  eligible_turns = 0
  game.define_singleton_method(:legal_cards) do |*args|
    enumerations += 1 if scoring
    super(*args)
  end
  150.times do
    break if env.replay.state[:phase] == :round_complete || env.finished?
    actor, replay = env.active_actor, env.replay
    actions = env.legal_actions(actor)
    enumerations = 0
    start_scans = forecast_scans
    scoring = true
    begin
      scores = actions.map { |action| game.bot_action_score(replay, actor, action) }
    ensure
      scoring = false
    end
    if replay.state[:phase] == :playing
      assert(scores.max.to_f.positive?, "#{id}: retained a card from a previous revision instead of a current legal preference")
      assert(enumerations <= 1, "#{id}: rebuilt the legal hand #{enumerations} times while scoring a single choice")
      unless id == 'hearts'
        eligible = replay.state[:hands].fetch(actor).size <= 4 && actions.filter_map { |action| action['card'] }.uniq.size > 1
        assert_equal(eligible ? 1 : 0, forecast_scans - start_scans, "#{id}: preparation must match an actual endgame choice")
        eligible_turns += 1 if eligible
      end
      checks += 1
    end
    choice = GameRoomBots.choose(game.bot_strategy, actions: actions, actor: actor,
      random_source: random, game: game, replay: replay)
    assert_equal(:ok, env.step(choice, actor: actor))
    assert(identity.equal?(env.replay), "#{id}: test stopped exercising an in-place replay")
  end
  assert(checks >= 28, "#{id}: did not check repeated turns of the same actor")
  assert(eligible_turns.positive?, "#{id}: no endgame choices were exercised") unless id == 'hearts'
end
puts 'PASS current preferred card across in-place replay revisions, same actor, every legal candidate and four production deals'
