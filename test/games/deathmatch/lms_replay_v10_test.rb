require 'json'
def _(text); text; end
require_relative '../../../games/deathmatch'
require_relative '../../../lib/game_repository'
require_relative '../../../lib/presentation_replay'
require_relative '../../../lib/game_event_presenter'
require_relative '../../support/deathmatch_rules'
def assert(value, message); raise message unless value; end
fixture = DeathmatchRulesTest
game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: fixture::Transport.new)
[5, 10, 20].each do |limit|
  session = fixture.session(options: {'mode' => 'lms', 'round_limit' => limit})
  events = []
  cache = GameRoomPresentationReplay.new(game, repository)
  cache.remember(session, game.replay(session, [], repository))
  limit.times do |round|
    batch = 3.times.map { |index| fixture.event('dm_kill', "#{round * 3 + index + 1}:0:1", id: events.length + index + 1) }
    batch << fixture.event('dm_round_end', "#{round + 1}:#{(round + 1) * 3}", id: events.length + 4)
    events.concat(batch)
    replay = game.replay(session, events, repository)
    assert(replay.accepted_events.last(4) == batch, 'Owner round-end event was not accepted')
    assert(replay.finished? == (round == limit - 1), "Wrong first-to-#{limit} match boundary")
    cache.transitions(session, replay, batch).each do |id, (_before, after)|
      expected = game.replay(session, events.take_while { |event| event['__id'] <= id }, repository)
      assert(after.to_h == expected.to_h, 'Incremental presentation differs from full accepted replay')
    end
    unless replay.finished?
      start = fixture.event('dm_round_start', "#{round + 2}:#{(round + 1) * 3}", id: events.length + 1)
      events << start
      cache.transitions(session, game.replay(session, events, repository), [start])
    end
  end
  final = game.replay(session, events, repository)
  assert(final.winner == 'Alice' && final.state[:round_scores] == [limit, 0], 'Wrong match winner or score')
  extra = fixture.event('dm_round_start', "#{limit + 1}:#{limit * 3}", id: events.length + 1)
  assert(game.replay(session, events + [extra], repository).to_h == final.to_h, 'Post-match event was accepted')
end
puts 'PASS first-to-5/10/20, every intermediate presentation prefix equals full replay, post-match transitions rejected'

session = fixture.session(options: {'mode' => 'lms'})
events = [fixture.event('dm_join', 'Carol', id: 1)]
3.times do |index|
  events << fixture.event('dm_kill', "#{index * 2 + 1}:0:1", id: events.length + 1)
  events << fixture.event('dm_kill', "#{index * 2 + 2}:1:0", id: events.length + 1)
end
events << fixture.event('dm_round_end', '1:6', id: events.length + 1)
events << fixture.event('dm_round_start', '2:6', id: events.length + 1)
%w[Alice Bob Carol Watcher].each do |viewer|
  spoken = []
  presenter = GameRoomEventPresenter.new(game: -> { game }, repository: -> { repository }, program: -> { nil },
    viewer: -> { viewer }, client: -> { nil }, surface_state: -> { {} }, clock: -> { 0.0 }, covered: -> { true },
    speech: ->(text) { spoken << text }, trace: ->(*_args, **_options) {}, history_changed: ->(*_args) {}, session_changed: -> {})
  presenter.process_new_events(game.replay(session, [], repository), session: session)
  final = game.replay(session, events, repository)
  presenter.process_new_events(final, session: session, background: true)
  assert(spoken.count('Round 1 ended in a draw.') == 1 && spoken.count('Round 2 started. Everyone has 3 lives.') == 1, 'Draw/start announcement lost or repeated')
  if %w[Alice Bob].include?(viewer)
    assert(spoken.include?('You lost a life. Lives left: 2.') && spoken.include?('You lost a life. Lives left: 1.') &&
      spoken.count('You are out until the round ends.') == 1, 'Batched life/out announcements used later-round state')
  elsif viewer == 'Carol'
    assert(spoken.count('You will enter at the start of the next round.') == 1, 'Late entrant was not told to wait')
  else
    assert(spoken.none? { |text| text.start_with?('You ') }, 'Observer heard another player personal announcement')
  end
  previous = spoken.dup
  3.times { presenter.process_new_events(game.replay(session, events, repository), session: session) }
  assert(spoken == previous, 'Reconnect/replay/return duplicated announcements')
end
puts 'PASS actual event presenter: batched life losses/out, waiting entrant, observer, draw/start and replay/foreground deduplication'
