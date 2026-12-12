require_relative "../../support/private_card_games"
require_relative "../../../games/hearts_support/hearts_table"

game = GameRoomGames::HeartsTable.new
h, runners = PrivateCardGamesTest.create(game, users: %w[Alice Bob Carol Dan])
begin
  PrivateCardGamesTest.assert_private(h)
  pass_count, pass_views = 0, {}
  65.times do
    replay = h.replay(h.users.first)
    actor = replay.current_player
    action = if replay.state[:phase] == :opening
      actor = h.users.find { |viewer| game.automatic_action(h.replay(viewer), viewer) }
      game.automatic_action(h.replay(actor), actor) if actor
    elsif replay.state[:phase] == :passing
      # Four clients read the same stack before any of their selections arrive.
      pass_views = h.users.to_h { |user| [user, h.replay(user)] } if (pass_count % h.users.size).zero?
      actor = h.users.reverse.rotate(pass_count / h.users.size)[pass_count % h.users.size]
      game.legal_actions(pass_views.fetch(actor), actor).first
    elsif actor
      game.legal_actions(h.replay(actor), actor).first
    end
    assert(action, "Missing action in #{replay.state[:phase]}, actor #{actor.inspect}, hands #{replay.state[:hands].transform_values(&:size)}, views #{h.users.map { |viewer| current = h.replay(viewer); [viewer, current.current_player, current.state[:passes], current.accepted_events.last&.fetch("action")] }.inspect}")
    if replay.state[:phase] == :passing
      h.as(actor) do
        result = runners.fetch(actor).submit(session:h.session, replay:pass_views.fetch(actor), selection:action, actor:actor)
        assert(result.first == :ok, "The session refused a simultaneous private pass: #{result.first}")
      end
      pass_count += 1
    else
      PrivateCardGamesTest.submit(h, runners, actor, action)
    end
    if action['kind'] == 'card' && replay.state[:phase] == :passing
      after = h.replay(actor)
      hand = game.surface_spec(after, actor).zones.first
      outgoing = after.state[:passes].fetch(actor, [])
      assert((hand.cards.map(&:id) & outgoing).empty?, 'A committed private card remained selectable')
      assert(hand.cards.map(&:id) == hand.cards.sort_by { |card| card.sort_keys['colour'] }.map(&:id),
        'The private hand lost suit sorting during passing')
      before = Marshal.dump(after)
      game.shortcut_feature_data(:hand, after, actor)
      assert(Marshal.dump(after) == before, 'The private hand reminder changed its audit')
    end
  end
  scores = h.users.map do |viewer|
    replay = h.replay(viewer)
    assert(replay.state[:phase] == :round_complete, "Wrong final phase: #{replay.state[:phase]}")
    replay.state[:scores]
  end
  assert(scores.uniq.one?, "Viewers disagree on scores")
  assert([26, 78].include?(scores.first.values.sum), "Invalid score")
  puts "PASS Hearts private passing and complete round"
ensure
  runners.each_value(&:close)
end

# Exercise the fourth deal through the ordinary private ready/take events,
# without needing to replay three unrelated full rounds in every CI run.
keep_game = Class.new(GameRoomGames::HeartsTable) do
  private
  def initial_state(players, options)
    super.merge(round: 3)
  end
end.new
keep, workers = PrivateCardGamesTest.create(keep_game, users: %w[Alice Bob Carol Dan])
begin
  keep.users.each do |viewer|
    opened = keep.replay(viewer)
    receipts = opened.accepted_events.select { |e| e['action'] == 'initial_hand' }
    notices = opened.history.select { |e| e.text == 'Keep all your cards this deal.' }
    assert(opened.state[:round] == 4 && receipts.size == 4)
    assert(notices.size == 1 && notices.first.event_id == keep.repositories.fetch(viewer).event_id(receipts.last),
      'Announce a no-passing deal once, after all four players have their cards')
  end
  PrivateCardGamesTest.assert_private(keep)
  first = keep.replay(keep.users.first)
  opener = first.current_player
  assert(opener && first.accepted_events.count { |e| e['action'] == 'hearts_open' } == 1,
    "Expected one automatic reveal, phase #{first.state[:phase]}, current #{opener}")
  assert(keep.replay(opener).state[:hands][opener].include?('2C'), 'Wrong opening seat')
  52.times do |index|
    actor = keep.replay(opener).current_player
    own = keep.replay(actor)
    assert(own.state[:phase] == :playing && own.state[:play_count] == index)
    PrivateCardGamesTest.submit(keep, workers, actor, keep_game.legal_actions(own, actor).first)
  end
  results = keep.users.map do |viewer|
    closed = keep.replay(viewer)
    assert(closed.state[:phase] == :round_complete,
      "Valid hold deal failed the round audit: #{closed.state[:phase]} #{closed.state[:private_error]}")
    assert(closed.history.count { |entry| entry.kind == :round_result }.between?(4, 5))
    closed.state[:scores]
  end
  assert(results.uniq.one? && [26, 78].include?(results.first.values.sum), 'Wrong private hold scores')
  # Verify that a different opening seat cannot be accepted just because
  # all the subsequent plays happen to be legal.
  invalid = Marshal.load(Marshal.dump(keep.replay(opener).state))
  log = invalid.fetch(:private_round_actions)
  last = log.pop
  invalid[:phase] = :private_round_end
  audit_repo = keep.repositories.fetch(opener).dup
  wrong = (keep.users - [opener]).first
  audit_repo.define_singleton_method(:actor_of) do |record, session|
    record['action'] == 'hearts_open' ? wrong : super(record, session)
  end
  keep_game.send(:private_after_event, invalid, last, keep.session, audit_repo, [])
  assert(invalid[:private_error] == :invalid_round && invalid[:scores].values.all?(&:zero?),
    'Wrong opening seat must still invalidate the round and its scores')
  puts 'PASS Hearts private hold: all 52 cards, audited result on all four clients'
ensure
  workers.each_value(&:close)
end
