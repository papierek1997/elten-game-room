require_relative '../support/session_runner'
require_relative '../../games/audio_ball'
require_relative '../../games/axel_pong'

[GameRoomGames::AudioBall, GameRoomGames::AxelPong].each do |klass|
  game, reader = klass.new, klass.new
  room = NativeRoomHarness.new(game: game, users: %w[Alice Bob])
  room.start
  repo = room.repositories.fetch('Alice')
  context = GameRoomGames::ActionContext.new(table_owner: 'Alice', now: 1000,
    random_source: GameRoomRandom::SeededSource.new(9), local_data: {})
  ball = game.id == 'audio_ball'
  room.submit('Alice', context: context) if ball
  action = ball ? 'audio_ball_point' : 'pong_point'
  applied = 0
  ordinary = reader.method(:apply_score_event)
  reader.define_singleton_method(:apply_score_event) { |*args| applied += 1; ordinary.call(*args) }
  inspect_view = ->(view) { [view.players, view.state, view.winner, view.draw, view.accepted_events.to_a, view.history.to_a] }
  66.times do |index|
    before = repo.snapshot_for(room.session, read_only: true)
    if [7, 31, 63].include?(index)
      reader.replay(before.session, before.events, repo)
    end
    side = index < 64 ? index % 2 : 0
    context.local_data = {action=>"#{index}:#{side}#{':timeout' if index == 7}"}
    room.submit('Alice', context: context)
    next unless [7, 31, 63, 65].include?(index)
    after = repo.snapshot_for(room.session, read_only: true)
    assert(after.events.is_a?(GameRoomSnapshot::Log) && after.events.frozen?)
    applied = 0
    replay = reader.replay(after.session, after.events, repo)
    assert(applied == 1, "#{game.id}: appended point reapplied #{applied} rows") unless index == 65
    expected = inspect_view.call(klass.new.replay(after.session, after.events.to_a, repo))
    assert_equal(expected, inspect_view.call(replay))
    replay.state[:scores].clear
    applied = 0
    assert_equal(expected, inspect_view.call(reader.replay(after.session, after.events, repo)))
    assert_equal(0, applied, 'Rereading the same log re-applied old goals')
  end
  last = room.replay('Alice')
  assert_equal([[34,32], 'Alice'], [last.state[:scores], last.winner])
  room.assert_converged('Complete match including a timeout and two-point margin', expected_count: ball ? 67 : 66)
  snap = repo.snapshot_for(room.session, read_only: true)
  # Old ids, new authenticated context: the first untrusted point cannot
  # count, nor may later numbered claims leap over it.
  revised = snap.events.map { |e| e['action'] == action && e['value'] == '0:0' ? e.merge('__insertion_user'=>'Visitor') : e }
  edited = GameRoomSnapshot::Log.from_owned(revised)
  rewound = reader.replay(snap.session, edited, repo)
  assert_equal([nil, [0,0]], [rewound.winner, rewound.state[:scores]])
  assert_equal(inspect_view.call(klass.new.replay(snap.session, revised, repo)), inspect_view.call(rewound))
end
puts 'PASS authenticated public points: two games, bounded append, identical/corrected log, timeout and complete score'
