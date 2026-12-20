require_relative "../../support/krowa"
require_relative "../../../lib/game_sounds"

run = KrowaTestGame.new
assert(run.automatic == :ok && run.replay.state[:phase] == :active, "prepare solo")
assert(run.guess("Carol", "kot") == :not_player, "observer submitted")
assert(run.guess("Alice", "koty") == :wrong_length, "length validation")
assert(run.guess("Alice", "las") == :ok && run.automatic == :ok, "wrong but legal attempt")
assert(run.guess("Alice", "las") == :duplicate, "duplicate attempt accepted")
assert(run.guess("Alice", "kot") == :ok && run.automatic == :ok, "winning guess")
assert(run.replay.state[:phase] == :revealing, "commit checked before reveal")
assert(run.automatic == :ok && run.replay.winner == "Alice", "solo reveal")
assert(run.replay.history.count { |entry| entry.kind == :solution } == 1, "repeated solution")

race = KrowaTestGame.new(variant: "race", players: %w[Alice Bob Carol])
race.automatic
race.context.now += 0.125
race.guess("Alice", "kot")
race.guess("Bob", "kot")
race.automatic; race.automatic
assert(race.replay.state[:results]["Alice"][:elapsed] == 125, "race loses millisecond clock")
assert(race.replay.state[:phase] == :active, "remaining contender denied first attempt")
race.guess("Carol", "las"); race.automatic
before = race.replay
race.automatic
assert(race.replay.state[:winners] == %w[Alice Bob], "co-winners lost")
%w[Alice Bob].each { |player| assert(GameRoomSounds.result_cue(race.game, before, race.replay, player) == "win_party", "#{player} hears loss") }
assert(GameRoomSounds.result_cue(race.game, before, race.replay, "Carol") == "lose_party", "loser hears win")

timed = KrowaTestGame.new(variant: "race", players: %w[Alice Bob Carol], scoring: "time")
timed.automatic
timed.context.now += 0.321
timed.guess("Alice", "kot"); timed.automatic
timed.context.now += 0.111
timed.guess("Bob", "kot"); timed.automatic; timed.automatic
assert(timed.replay.state[:winners] == ["Alice"], "time ranking changed")

%w[attempts time].each do |criterion|
  [:solve, :surrender].each do |resolution|
    last = KrowaTestGame.new(variant: 'race', players: %w[Alice Bob Carol], scoring: criterion)
    last.automatic
    last.surrender('Bob'); last.surrender('Alice')
    assert(last.game.active_actors(last.replay) == ['Carol'], 'A race without a solved word must remain playable')
    assert(last.replay.state[:solution].nil? && last.automatic.nil?, 'The word was disclosed before the last person finished')
    if resolution == :solve
      last.guess('Carol', 'las'); last.automatic
      assert(last.guess('Carol', 'kot') == :ok, 'A wrong attempt prematurely ended the race')
      last.automatic
    else
      assert(last.surrender('Carol') == :ok, 'The last player could not give up')
    end
    last.automatic
    assert(last.replay.finished? && last.replay.state[:winners] == (resolution == :solve ? ['Carol'] : []), 'Wrong outcome after the others surrendered')
  end
end
archived = KrowaTestGame.new(variant:'race', players:%w[Alice Bob])
archived.automatic
round = archived.events.find { |event| event['action'] == 'krowa_round' }
round['value'] = JSON.generate(JSON.parse(round['value']).take(4))
archived.surrender('Alice'); archived.automatic
assert(archived.replay.finished? && archived.replay.draw && archived.replay.state[:results]['Bob'][:race_closed],
  'An old, already revealed draw became an unfinished or differently scored race')

tower = KrowaTestGame.new(variant: "tower", players: %w[Alice Bob])
tower.automatic
assert(tower.guess("Bob", "las") == :not_your_turn, "tower wrong turn")
tower.guess("Alice", "las"); tower.automatic
assert(tower.game.describe_event(tower.events.last, tower.repository, tower.replay, "Bob").any? { |text| text.include?("Alice: las") },
  "Team Tower did not announce the guessing player")
assert(tower.replay.current_player == "Bob", "tower turn did not advance")
tower.guess("Bob", "kot"); tower.automatic; tower.automatic
assert(tower.replay.state[:completed] == [{word: "kot", attempts: 2}], "tower completion")
first, last = tower.game.round_timing_event_ids(tower.replay, repository: tower.repository)
assert(first && last == tower.events.last['id'], 'word round duration does not stop at the accepted solution')
tower.automatic
assert(tower.replay.current_player == "Alice" && tower.replay.state[:round] == 2, "next word turn")
assert(tower.game.round_timing_event_ids(tower.replay, repository: tower.repository).last.nil?, 'new word keeps the previous round end time')
assert(tower.surrender("Bob") == :not_host, "non-host ended tower")
tower.surrender("Alice"); tower.automatic
assert(tower.replay.finished?, "tower surrender")

solo = KrowaTestGame.new(variant: 'tower_solo')
%w[daily random tower_solo tower race].each do |variant|
  options = solo.game.normalize_options('variant' => variant)
  bounds = [solo.game.minimum_players_for_options(options), solo.game.maximum_players_for_options(options)]
  assert(bounds == (%w[race tower].include?(variant) ? [2, 8] : [1, 1]), "Incorrect seat range for #{variant}")
end
solo_options = {'variant' => 'tower', 'tower_mode' => 'solo'}
assert(solo.game.minimum_players_for_options(solo_options) == 1 && solo.game.maximum_players_for_options(solo_options) == 1,
  'Solo Tower advertised multiplayer seats')
solo.automatic
assert(solo.replay.current_player == 'Alice' && solo.game.save_game_error(solo.replay).nil?, 'Solo Tower cannot play and save')
assert(solo.guess('Alice', 'las') == :ok && solo.automatic == :ok && solo.replay.current_player == 'Alice', 'Solo Tower changed turns')
%w[Alice Carol].each do |viewer|
  assert(solo.game.describe_event(solo.events.last, solo.repository, solo.replay, viewer) == ['las, 0 of 3.'],
    "Solo Tower included the player's nickname in the guess announcement")
end
before = solo.replay
assert(solo.guess('Alice', 'kot') == :ok && solo.automatic == :ok && solo.automatic == :ok, 'Solo Tower cannot complete a round')
assert(GameRoomSounds.result_cue(solo.game, before, solo.replay, 'Alice').nil?, 'Solving a Tower word played a loss cue')
assert(solo.replay.state[:completed].size == 1 && solo.automatic == :ok && solo.replay.state[:round] == 2, 'Solo Tower did not continue')
invalid_solo = KrowaTestGame.new(variant: 'tower', tower_mode: 'solo', players: %w[Alice Bob])
assert(invalid_solo.replay.state[:phase] == :invalid, 'Solo Tower admits a second player')
assert(solo.game.join_as_observer?(solo.replay.state[:options], viewer: "Carol", owner: "Alice") &&
  !solo.game.role_selection_allowed?(solo.replay.state[:options]), 'Solo Tower lets visitors join as players')
assert(!invalid_solo.game.result_sound_cue(before_replay: before, after_replay: invalid_solo.replay,
  viewer: 'Alice', default_cue: nil), 'Invalid Tower setup played a loss cue')

%w[team solo].each do |mode|
  players = mode == 'team' ? %w[Alice Bob] : ['Alice']
  [false, true].each do |legacy|
    variant = legacy && mode == 'solo' ? 'tower_solo' : 'tower'
    run = KrowaTestGame.new(variant: variant, tower_mode: legacy ? nil : mode, players: players)
    misses = %w[las dom rak sok mat bor tur lis sen pas wir ryt mur nic bak]
    bank = GameRoomGames::KrowaWordBank.new(GameRoomKrowa::WordRepository.new(['kot'] + misses))
    run.instance_variable_set(:@game, GameRoomGames::Krowa.new(bank: bank))
    run.automatic
    if legacy
      round = run.events.first
      round['value'] = JSON.generate(JSON.parse(round['value']).first(4))
    end
    limit = legacy ? 15 : 10
    misses.first(limit).each_with_index do |word, index|
      assert(run.replay.state[:phase] == :active, "Tower ended before attempt #{index + 1}")
      assert(run.guess(run.replay.current_player, word) == :ok && run.automatic == :ok, 'Tower did not score guess')
    end
    before = run.replay
    assert(before.state[:phase] == :revealing && run.automatic == :ok && run.replay.finished?, 'Tower did not finish and reveal')
    players.each do |player|
      assert(GameRoomSounds.result_cue(run.game, before, run.replay, player) == 'lose_party', "#{mode} Tower omitted the loss cue")
    end
    assert(GameRoomSounds.result_cue(run.game, before, run.replay, 'Carol').nil?, 'Observer heard the loss cue')
    assert(GameRoomSounds.result_cue(run.game, nil, run.replay, 'Alice').nil?, 'Replaying a finished Tower repeated the loss cue')
  end
end

daily = KrowaTestGame.new(variant: "daily")
daily.context.now += 172_800 # Game epoch cannot choose the real calendar day.
assert(daily.automatic == :ok && daily.replay.state[:day] == "2026-09-18", "daily used game epoch")
assert(daily.game.save_game_error(daily.replay), "daily save offered")
assert(daily.game.table_join_error({"variant" => "daily"}, viewer: "Bob", owner: "Alice"), "daily observer allowed")
assert(daily.game.join_as_observer?({"variant" => "random"}, viewer: "Bob", owner: "Alice"), "random player not observer")
assert(!daily.game.role_selection_allowed?({"variant" => "random"}), "solo roles exposed")
assert(!daily.game.supports_bots?, "Krowa bots unexpectedly enabled")

failed = KrowaTestGame.new
failed.program.fail_write = true
assert(failed.automatic == :local_storage_unavailable, "storage exception escaped")
assert(failed.events.empty? && failed.replay.state[:phase] == :setup, "unwritten secret broadcast")
retrying = KrowaTestGame.new
selection = retrying.game.automatic_action(retrying.replay, "Alice", context: retrying.context)
first = retrying.game.action_for(selection, retrying.replay, "Alice", context: retrying.context)
again = retrying.game.action_for(selection, retrying.replay, "Alice", context: retrying.context)
assert(first.last.events.map(&:value) == again.last.events.map(&:value), "retry changed committed word")

expected = {"daily" => %w[variant], "random" => %w[variant length], "race" => %w[variant length race_scoring],
  "tower" => %w[variant], "tower_solo" => %w[variant]}
expected.each do |variant, keys|
  options = daily.game.normalize_options("variant" => variant)
  visible = daily.game.effective_option_definitions(options).select { |definition| daily.game.option_visible?(definition, options) }.map(&:key)
  assert(visible == keys, "irrelevant options for #{variant}: #{visible}")
end
assert(daily.game.normalize_options(variant: "tower", tower_mode: "solo").values_at("variant", "tower_mode") == ["tower_solo", nil],
  "Solo Tower saved with the combined settings was not loaded")
assert(daily.game.remembered_table_creation_options(solo_options)["variant"] == "tower_solo",
  "The combined solo preference was not migrated in the editor")
assert(daily.game.normalize_options("variant" => "tower", "tower_mode" => "team")["variant"] == "tower",
  "Team Tower saved with the combined settings was not loaded")
puts "Krowa: Tower modes, announcements, versioned limits, loss cue, milliseconds, membership, storage and options OK"
