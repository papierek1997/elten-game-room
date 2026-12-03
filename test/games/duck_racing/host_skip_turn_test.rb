require_relative '../../support/ui'
require_relative '../../support/duck_game_adapter'
require_relative '../../support/session_runner'
require_relative 'bots_helpers'

# The new host can receive the role before the local game screen publishes
# its new permissions. No human action is legal on a blocked racer's turn.
[['golden_sleep', 10, 3, 1, :skip_turns, 2],
 ['guided_missile', 5, 2, 0, :frozen_turns, 1]].each do |type, seed, laps, seat, penalty, count|
  game = DuckBotFixture.game
  opts = game.table_creation_options('laps' => laps, 'question_language' => 'en', 'challenges' => ['copy_number'])
  h = DuckGameAdapterTest::NativeHarness.new(game: game, users: %w[Alice Bob], options: opts)
  runner = nil
  begin
    h.start
    h.submit_at({'kind'=>'duck', 'action'=>'start'}, actor: 'Alice', at: 1_000_000, seed: seed)
    card = h.replay('Alice').state[:race][:racers][0][:hand].find { |c| c.type == type } || raise('Fixture deal changed')
    play = {'kind'=>'play', 'target'=>1, 'card'=>card.id}
    h.submit_at({'kind'=>'duck', 'action'=>'race', 'input'=>play}, actor: 'Alice', at: 1_000_050)
    if penalty == :skip_turns
      h.submit_at({'kind'=>'duck', 'action'=>'race', 'input'=>{'kind'=>'roll'}}, actor: 'Alice', at: 1_000_100, seed: 0)
    end
    blocked = h.replay('Bob')
    raise 'Did not reach the expected blocked turn' unless blocked.current_player == h.users[seat] &&
      blocked.state[:race][:racers][seat][penalty] == count && !blocked.state[:round]
    runner = runner_for(h, 'Bob')
    guest = GameRoomGames::ActionContext.new(local_data: {'duck_host'=>false, 'duck_seat'=>1})
    runner.publish_view(session: h.session, replay: blocked, busy: false, context: guest)
    step(h, runner, 'Bob')
    raise 'A guest tried to skip a human turn' if game.automatic_action_due?(blocked, 'Bob', context: guest)
    h.as('Alice') { h.transports.fetch('Alice').transfer_room_owner(h.table, 'Bob') }
    3.times { step(h, runner, 'Bob') }
    session = h.repositories.fetch('Bob').snapshot_for(h.session).session
    raise 'New owner or pending turn not preserved' unless session['__table_owner'] == 'Bob' &&
      h.replay('Bob').state[:race][:racers][seat][penalty] == count
    host = GameRoomGames::ActionContext.new(local_data: {'duck_host'=>true, 'duck_seat'=>1})
    6.times do
      runner.publish_view(session: session, replay: h.replay('Bob'), busy: false, context: host)
      step(h, runner, 'Bob')
    end
    after = h.replay('Bob')
    writes = []
    delta = after.accepted_events.drop(blocked.accepted_events.size)
    GameRoomActionPayload.each(delta, game.id, h.repositories.fetch('Bob'), session) do |data, _actor, _fragments|
      writes << [data['action'], data.dig('input', 'kind')]
    end
    change = [after.current_player, after.state[:race][:racers][seat][penalty], writes]
    raise "Wrong turn, penalty or moves after #{type}: #{change.inspect}" unless change == [h.users[1-seat], count - 1, [['race','skip']]]
    raise 'The next human turn must not auto-skip' if game.automatic_action_due?(after, 'Bob', context: host)
    if penalty == :frozen_turns
      raise 'Thaw did not restore feathers' unless after.state[:race][:racers][seat][:feathers] == GameRoomDuckRacing::Feathers::THAW_GRANT
    end
    h.assert_converged('automatic skip after host transfer')
  ensure
    runner&.close
    if h.session
      owner = h.repositories.fetch('Bob').snapshot_for(h.session)&.session&.fetch('__table_owner', nil)
      h.as(owner) { h.view(owner)&.close } if owner
    end
  end
end
puts 'PASS Duck Racing host transfer: delayed view, one automatic skip, thaw and ordinary next turn'
