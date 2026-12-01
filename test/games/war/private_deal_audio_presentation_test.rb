require_relative '../../support/private_card_games'
require_relative '../../../games/war'
require_relative '../../../lib/game_event_presenter'

game = GameRoomGames::War.new
players = %w[Alice Bob Carol]
h, runners = PrivateCardGamesTest.create(game, users: players)
begin
  h.add_client('Watcher')
  assert(h.join('Watcher'), 'Observer could not join')
  first = h.replay('Alice').current_player
  PrivateCardGamesTest.submit(h, runners, first, game.legal_actions(h.replay(first), first).fetch(0))
  (players + ['Watcher']).each do |user|
    repository = h.repositories.fetch(user)
    snapshot = repository.snapshot_for(h.session)
    replay = game.replay(snapshot.session, snapshot.events, repository)
    actions = replay.accepted_events.map { |event| event['action'] }
    assert(actions.first == 'deal' && actions.count('private_ready') == 3 &&
      actions.count('initial_hand') == 3 && actions.last == 'play', 'Missing private deal or first turn')
    sounds = []
    output = Object.new
    output.define_singleton_method(:play_sound_from_asset) { |asset, **_options| sounds << asset; nil }
    presenter = GameRoomEventPresenter.new(game: -> { game }, repository: -> { repository },
      program: -> { output }, viewer: -> { user }, client: -> {}, surface_state: -> { {} },
      clock: -> { 1.0 }, covered: -> { false }, speech: ->(*) {}, trace: ->(*) {}, session_changed: -> {})
    presenter.last_seen_event_id = 0
    2.times { presenter.process_new_events(replay, session: snapshot.session, source_events: snapshot.events) }
    assert(sounds.grep(/\A(?:shuffle|play|draw|war_open)\z/) == %w[shuffle play],
      "#{user}: dealing and a single real play produced #{sounds.inspect}")
  end
ensure
  runners.each_value(&:close)
end
puts 'PASS private War presentation: one shuffle, silent setup receipts and one card played for participants and observer'
