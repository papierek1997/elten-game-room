require_relative '../support/private_card_games'
require_relative '../../games/uno'

game = GameRoomGames::Uno.new
h, runners = PrivateCardGamesTest.create(game, users: %w[Alice Bob Carol],
  options: {'interceptions'=>true}, random_values: Array.new(16, 8), clock: ClockEventContract::ManualTime.new)
begin
  80.times do
    break unless game.send(:private_waiting?, h.replay('Alice').state)
    PrivateCardGamesTest.tick(h, runners)
  end
  active = h.replay('Alice').current_player
  player = (h.users - [active]).first
  mine = h.replay(player)
  held = mine.state[:hands].fetch(player)
  cards = held.reject { |card| game.send(:interceptable?, mine.state, card) || mine.state[:private_public].include?(card) }
  assert(cards.size >= 2, 'The fixture needs two different still-private wrong cards')
  selection = ->(card) { {'kind'=>'card', 'action'=>'select', 'card_id'=>card, 'card'=>card} }
  plans = cards.first(2).map do |card|
    status, plan = game.action_for(selection.call(card), mine, player)
    assert(status == :ok, 'A missed interception must still incur its normal penalty')
    command = plan.events.fetch(0)
    [command.action, command.value, command.pool_request]
  end
  assert(plans.uniq.one? && plans.first.last == {'operation'=>'claim'}, 'Public penalty data revealed which held card was selected')
  displayed = mine.dup
  displayed.state = mine.state.merge(private_viewer: player.upcase)
  status, case_plan = game.action_for(selection.call(cards.first), displayed, player.upcase)
  assert(status == :ok && case_plan.events.first.value == plans.first[1], 'A different spelling of the same account changed its private claim')
  _status, original_plan = game.action_for(selection.call(cards.first), mine, player)
  receipt = GameRoomPrivateCardLedger.locate(mine.state, player, cards.first)
  assert(receipt && !GameRoomPrivateCardLedger.known?(mine.state, receipt), 'Fixture card was already public')
  before = h.events(player).size
  PrivateCardGamesTest.submit(h, runners, player, selection.call(cards.first))
  h.users.each do |viewer|
    after = h.replay(viewer)
    rows = h.events(viewer).drop(before)
    assert(rows.one? && !rows.first['__server_pool'], 'Charging a penalty opened a server-held card')
    assert(after.state[:scores] == mine.state[:scores].merge(player=>mine.state[:scores].fetch(player) + 3), 'Penalty affected the wrong score')
    assert(after.current_player == active && after.state[:discard] == mine.state[:discard], 'Miss altered the turn or pile')
    assert(after.history.last.key.start_with?('too_late:') && after.history.last.actor == player, 'Missing or wrongly attributed feedback')
    assert(!GameRoomPrivateCardLedger.known?(after.state, receipt), 'The retained card became public')
    assert(after.state[:hands].fetch(player) == held, 'The penalised player lost a card') if viewer == player
  end
  PrivateCardGamesTest.assert_private(h)
  accepted = h.replay(player)
  h.write(player, original_plan.events)
  again = h.replay(player)
  assert(h.events(player).size == before + 2 && again.accepted_events == accepted.accepted_events &&
    again.state[:scores] == accepted.state[:scores], 'A retried receipt charged a second penalty')
  puts 'PASS a known missed private UNO interception changes only the authenticated player score; no card receipt or identity is disclosed'
ensure
  runners.each_value(&:close)
  h.as('Alice') { h.view('Alice')&.close }
end
