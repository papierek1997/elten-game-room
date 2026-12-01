require_relative '../../support/new_games_fixture'

game = GameRoomGames::Uno.new
players = %w[Alice Bob Carol]
repository = NewGames116Repository.new(players)
hidden = game.default_options.merge('allow_optional_draw' => false, 'maximum_optional_draws' => 17)
assert(game.options_summary(hidden).include?('optional draw limit: 0'), 'The room advertises voluntary draws even though none are allowed')
assert(game.options_summary(hidden.merge('allow_optional_draw' => true)).include?('optional draw limit: 17'),
  'Re-enabling optional draws lost the selected limit')
deal = { 'id' => 1, 'actor' => 'Alice', 'action' => 'deal', 'value' => '1|0|0000000000000000000000000000000b|0' }
[-5, 0, 3].each do |hidden_limit|
  [false, true].each do |draw_until|
    options = game.default_options.merge('allow_optional_draw' => false,
      'maximum_optional_draws' => hidden_limit, 'draw_until_playable' => draw_until)
    assert(game.validation_error(options, player_count: 3).nil?, 'An inactive control became a validation error')
    session = { 'options' => JSON.generate(game.game_start_options(options, players: players)) }
    replay = game.replay(session, [deal], repository)
    actor = replay.current_player
    assert(replay.accepted_events == [deal] && !game.send(:has_playable_card?, replay.state, actor), 'Fixture no longer has a necessary draw')
    assert(game.legal_actions(replay, actor).any? { |action| action['action'] == 'draw' }, 'Hidden optional limit removed the only legal move')
    status, plan = game.action_for({ 'kind' => 'command', 'action' => 'draw' }, replay, actor)
    assert(status == :ok, "Hidden limit #{hidden_limit} blocks necessary draw")
    events = [deal] + plan.events.each_with_index.map do |command, index|
      { 'id' => index + 2, 'actor' => actor, 'action' => command.action, 'value' => command.value }
    end
    continued = game.replay(session, events, repository)
    assert(continued.accepted_events == events && continued.state[:hands][actor].size > replay.state[:hands][actor].size,
      'Allowed necessary draw was not accepted in replay')
  end
end

# Once a player does have an ordinary playable card, disabling optional draw
# still forbids taking another card. Find a bounded deterministic real deal.
session = { 'options' => JSON.generate(game.default_options.merge('allow_optional_draw' => false, 'maximum_optional_draws' => 0)) }
playable = (0...32).filter_map do |seed|
  event = deal.merge('value' => "1|0|#{seed.to_s(16).rjust(32, '0')}|0")
  replay = game.replay(session, [event], repository)
  replay if game.send(:has_playable_card?, replay.state, replay.current_player) && replay.state[:pending_draw].zero?
end.first
assert(playable, 'No bounded ordinary playable fixture')
status, = game.action_for({ 'kind' => 'command', 'action' => 'draw' }, playable, playable.current_player)
assert(status == :cannot_draw, 'Ignoring an inactive limit enabled voluntary drawing')
options = game.table_creation_options('allow_optional_draw' => true, 'maximum_optional_draws' => 1)
assert(!game.validation_error(options, player_count: players.length), 'Invalid optional-draw fixture')
session = {'options' => JSON.generate(options)}
played = game.replay(session, playable.accepted_events.dup, repository)
actor = played.current_player
status, plan = game.action_for({'kind'=>'command', 'action'=>'draw'}, played, actor)
assert(status == :ok, 'A voluntary draw was not available at the start')
events = played.accepted_events + plan.events.map { |c| {'id'=>2, 'actor'=>actor, 'action'=>c.action, 'value'=>c.value} }
required = game.replay(session, events, repository)
choices = game.legal_actions(required, actor).map { |a| a['action'] }
assert(required.current_player == actor && required.state[:optional_draws] == 1, 'Real draw did not reach the limit')
assert(choices.include?('play') && (choices & %w[pass draw]).empty?, 'At the limit the bot can skip a card the player must play')
assert(game.action_for({'kind'=>'command', 'action'=>'pass'}, required, actor).first == :invalid, 'UI submitted an invisible pass')
puts 'PASS UNO inactive optional limit: real deal, zero/negative hidden values, necessary/optional draws, draw-until and accepted replay'
