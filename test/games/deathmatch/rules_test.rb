# encoding: UTF-8
require 'json'
def _(text); text; end
require_relative '../../../games/base'
require_relative '../../../lib/game_repository'
require_relative '../../../games/deathmatch' if File.file?(File.expand_path('../../../games/deathmatch.rb', __dir__))

$deathmatch_assertions = 0
$deathmatch_tests = 0

def assert(condition, message)
  $deathmatch_assertions += 1
  raise message unless condition
end

def deathmatch_test(name)
  yield
  $deathmatch_tests += 1
  puts "PASS Deathmatch: #{name}"
end

assert(defined?(GameRoomGames::Deathmatch), 'Deathmatch game definition is missing')
game = GameRoomGames::Deathmatch.new

deathmatch_test('table mode, frag limit and real-time capabilities') do
  assert(game.id == 'deathmatch' && game.name == 'Deathmatch', 'Deathmatch identity changed')
  assert(game.minimum_players == 2 && game.maximum_players == 8, 'Deathmatch must support two to eight players')
  assert(game.supports_bots? && !game.supports_bot_move_delay?, 'continuous bots inherited turn-based pacing')
  assert(game.session_runner? && game.background_client? && !game.supports_saved_games?, 'real-time match lost durable background execution or enabled saved games')
  assert(game.shortcut_features.empty?, 'turn-based shortcuts collide with arena controls')
  assert(game.effective_option_definitions.map(&:key) == %w[mode map frag_limit team_frag_limit round_limit], 'Deathmatch table options are not explicit')
  choices = game.effective_option_definitions.to_h { |definition| [definition.key, definition.choices.map(&:value)] }
  assert(choices.values_at('mode', 'frag_limit', 'team_frag_limit', 'round_limit') ==
    [%w[deathmatch team lms hill], [10, 20, 50, 100, 0], [5, 10, 20], [5, 10, 20]], 'unsupported mode or limit was offered')
  ordinary_maps = GameRoomDeathmatch::Maps.selectable.map(&:id) - [GameRoomDeathmatch::Hill::MAP_ID]
  assert(choices['map'].sort == ordinary_maps.sort && choices['map'].uniq == choices['map'], 'map choices omit or duplicate a selectable arena')
  assert(choices['map'].include?('arena') && choices['map'].include?('rtr_arena'), 'legacy and original RTR arenas are not separately selectable')
  assert(game.default_options == {'mode' => 'deathmatch', 'map' => 'rtr_arena', 'frag_limit' => 10,
    'team_frag_limit' => 10, 'round_limit' => 10}, 'Deathmatch defaults changed')
  assert(game.normalize_options('mode' => 'race', 'map' => 'missing', 'frag_limit' => -1) == game.default_options, 'invalid table choices did not use defaults')
  assert(game.normalize_options(frag_limit: '50')['frag_limit'] == 50, 'numeric frag-limit choices are not normalized')
  (2..8).each { |count| assert(game.options_error({}, player_count: count) == nil, 'legal roster was rejected') }
  [0, 1, 9].each { |count| assert(game.options_error({}, player_count: count), 'illegal roster was accepted') }
end

require_relative '../../support/deathmatch_rules'
fixture = DeathmatchRulesTest
transport = fixture::Transport.new
repository = GameRepository.new(nil, transport: transport)

deathmatch_test('owner admits a visitor through the existing authenticated controller path') do
  [%w[Alice Bob], %w[Bob Carol], ['bot:9:1', 'bot:9:2']].each do |players|
    session = fixture.session(players: players.freeze)
    replay = game.replay(session, [], repository)
    assert(replay.players == players && !replay.players.equal?(players), 'replay mutates the original start roster')
    assert(replay.state.values_at(:scores, :deaths, :kill_sequence, :owner) == [[0, 0], [0, 0], 0, 'Alice'], 'initial durable match state is incomplete')
    assert(replay.state[:options] == game.default_options && !replay.finished? && replay.current_player == nil, 'match did not start directly from its session')
    context = fixture.context(join: 'Dave')
    Session.name = 'Alice'
    actor = game.automatic_actor(replay, Session.name, table_owner: 'Alice')
    assert(actor == players.first, 'observer owner lost the original controller seat')
    assert(game.automatic_action_allowed?(replay, 'Alice', table_owner: 'Alice'), 'observer owner cannot schedule a join')
    assert(!game.automatic_action_allowed?(replay, 'Dave', table_owner: 'Alice'), 'spectator can publish a join directly')
    assert(game.automatic_action_due?(replay, actor, context: context), 'pending join did not wake the normal scheduler')
    selection = game.automatic_action(replay, actor, context: context)
    assert(selection == {'kind' => 'command', 'action' => 'dm_join', 'player' => 'Dave'}, 'join command contract changed')
    status, plan = game.action_for(selection, replay, actor, context: context)
    assert(status == :ok && plan.events.map { |e| [e.action, JSON.parse(e.value)] } == [['dm_join', [0, 2, 'Dave']]], 'join did not produce one revision-bound durable event')
    events = repository.append_events(session: session, sequence: 0, events: plan.events, actor: actor, controller: actor != Session.name)
    joined = game.replay(session, events, repository)
    assert(joined.players == players + ['Dave'], 'late join was not restored from durable events')
    assert(session['__players'] == players && repository.players_for(session) == players, 'late join rewrote the start roster')
    assert(joined.state.values_at(:scores, :deaths, :kill_sequence) == [[0, 0, 0], [0, 0, 0], 0], 'late entrant inherited scores or consumed a kill identifier')
    assert(joined.accepted_events == events, 'valid join was omitted from accepted history')
    assert(joined.history.last.actor == 'Dave' && game.describe_event(events.last, repository, joined, 'Bob').join.include?('Dave'), 'join has no public attributed announcement')
    assert(game.automatic_action(joined, actor, context: context) == nil, 'confirmed join was submitted again')
    assert(game.replay(session, events + events, repository).to_h == joined.to_h, 'duplicate join changed replay')
    Session.name = 'Dave'
    refused = false
    begin
      repository.append_events(session: session, sequence: 1, events: plan.events, actor: 'Dave')
    rescue ArgumentError
      refused = true
    end
    assert(refused, 'shared repository let a spectator publish directly')
  end
end

deathmatch_test('join validation rejects malformed, forged, stale and over-capacity admission') do
  session = fixture.session
  replay = game.replay(session, [], repository)
  invalid_names = [nil, 7, '', ' ', "Dave\n", "Da\0ve", ' Dave', 'Dave ', 'x' * 65, 'ALICE', 'bot:9:3']
  invalid_names.each do |name|
    context = fixture.context(join: name)
    selection = {'kind' => 'command', 'action' => 'dm_join', 'player' => name}
    assert(game.automatic_action(replay, 'Alice', context: context) == nil, "invalid join was scheduled: #{name.inspect}")
    assert(game.action_for(selection, replay, 'Alice', context: context) == [:invalid, nil], 'invalid name passed local join validation')
    assert(game.replay(session, [fixture.event('dm_join', name)], repository).to_h == replay.to_h, 'invalid join survived independent replay')
  end
  context = fixture.context(join: 'Dave')
  selection = {'kind' => 'command', 'action' => 'dm_join', 'player' => 'Dave'}
  assert(game.action_for(selection.merge('player' => 'Eve'), replay, 'Alice', context: context) == [:invalid, nil], 'join ignored exact local confirmation')
  assert(game.action_for(selection, replay, 'Dave', context: context) == [:invalid, nil], 'spectator coordinated its own admission')
  assert(game.action_for(selection, replay, 'Alice', context: fixture.context(owner: 'Mallory', join: 'Dave')) == [:invalid, nil], 'forged context owner was accepted')
  assert(game.action_for(selection, replay, 'Alice') == [:invalid, nil], 'missing owner context admitted a player')
  assert(game.action_for(nil, replay, 'Alice', context: context) == [:invalid, nil], 'malformed selection was not rejected')
  forged = fixture.event('dm_join', 'Dave', author: 'Dave', actor: 'Alice')
  assert(game.replay(session, [forged], repository).to_h == replay.to_h, 'claimed actor bypassed authenticated insertion user')
  events = []
  %w[Carol Dave Eve Frank Grace Heidi].each_with_index { |name, i| events << fixture.event('dm_join', name, id: i + 1) }
  full = game.replay(session, events, repository)
  assert(full.players.length == 8 && full.state[:scores].length == 8, 'six late joins did not fill the eight-player match')
  assert(game.replay(session, events + [fixture.event('dm_join', 'Ivan', id: 7)], repository).to_h == full.to_h, 'ninth player was admitted')
  assert(game.automatic_action(full, 'Alice', context: fixture.context(join: 'Ivan')) == nil, 'full match still schedules joins')
  long_name = 'x' * 64
  accepted = game.replay(session, [fixture.event('dm_join', long_name)], repository)
  assert(accepted.players.last == long_name, '64-character supported name was truncated or rejected')
  [[], ['Alice'], %w[Alice ALICE], ('A'..'I').to_a].each do |players|
    invalid = fixture.session(players: players)
    before = game.replay(invalid, [], repository)
    assert(game.replay(invalid, [fixture.event('dm_join', 'Dave')], repository).to_h == before.to_h, 'invalid start roster was repaired by late admission')
    assert(game.automatic_action(before, 'Alice', context: context) == nil, 'invalid start roster scheduled a join')
  end
end

deathmatch_test('late entrant scores through sequential owner kills and wins at the selected limit') do
  [10, 20, 50, 100].each do |limit|
    session = fixture.session(options: {'frag_limit' => limit})
    events = []
    Session.name = 'Alice'
    replay = game.replay(session, events, repository)
    first_context = fixture.context(join: 'Carol')
    selection = game.automatic_action(replay, 'Alice', context: first_context)
    assert(selection['action'] == 'dm_join', 'admission was not proposed')
    status, plan = game.action_for(selection, replay, 'Alice', context: first_context)
    events.concat(repository.append_events(session: session, sequence: events.length, events: plan.events))
    replay = game.replay(session, events, repository)
    assert(game.automatic_action(replay, 'Alice', context: fixture.context(join: 'Carol', kill: '1:0:1'))&.[]('action') == 'dm_kill', 'confirmed join blocked the next pending kill')
    limit.times do |i|
      value = "#{i + 1}:2:1"
      context = fixture.context(kill: value)
      selection = game.automatic_action(replay, 'Alice', context: context)
      assert(selection == {'kind' => 'command', 'action' => 'dm_kill', 'kill' => value}, 'durable kill command contract changed')
      status, plan = game.action_for(selection, replay, 'Alice', context: context)
      assert(status == :ok && plan.events.length == 1 && plan.events.first.value.length <= 64, 'confirmed kill did not use one bounded action')
      events.concat(repository.append_events(session: session, sequence: events.length, events: plan.events))
      replay = game.replay(session, events, repository)
      assert(replay.state.values_at(:scores, :deaths, :kill_sequence) == [[0, 0, i + 1], [0, i + 1, 0], i + 1], 'kill/death scores or sequence diverged')
      assert(game.participant_scores(replay) == {'Alice' => 0, 'Bob' => 0, 'Carol' => i + 1}, 'late entrant is absent from participant scores')
      assert(replay.finished? == (i + 1 == limit), 'match ended at the wrong frag limit')
      assert(game.automatic_action(replay, 'Alice', context: context) == nil, 'confirmed kill was submitted twice')
      assert(!game.describe_event(events.last, repository, replay, 'Carol').empty?, 'kill has no public announcement')
    end
    assert(replay.winner == 'Carol' && !replay.draw, 'late entrant cannot win')
    assert(replay.history.count { |entry| entry.kind == :result } == 1 && replay.history.last.actor == 'Carol', 'winner history was absent or repeated')
    assert(game.replay(session, events, repository).to_h == replay.to_h, 'completed match is not deterministic')
    after_end = [fixture.event('dm_join', 'Dave', id: 100), fixture.event('dm_kill', "#{limit + 1}:0:1", id: 101)]
    assert(game.replay(session, events + after_end, repository).to_h == replay.to_h, 'join or kill changed a finished match')
    assert(game.action_for({'kind' => 'command', 'action' => 'dm_join', 'player' => 'Dave'}, replay, 'Alice', context: fixture.context(join: 'Dave')) == [:finished, nil], 'finished match admitted a player')
    assert(!game.automatic_action_due?(replay, 'Alice', context: fixture.context(kill: "#{limit + 1}:0:1")), 'finished match kept waking the scheduler')
  end
end

deathmatch_test('surface exposes the replay roster, scores and late-join eligibility') do
  require_relative '../../support/ui'
  require_relative '../../../lib/game_surfaces'
  require_relative '../../../lib/game_surfaces/deathmatch_surface'
  session = fixture.session
  events = [fixture.event('dm_join', 'Carol'), fixture.event('dm_kill', '1:2:1', id: 2)]
  replay = game.replay(session, events, repository)
  observer = game.surface_spec(replay, 'Dave')
  assert(observer.is_a?(GameSurfaces::DeathmatchSpec) && observer.game_id == 'deathmatch', 'surface uses the wrong game specification')
  assert(observer.players == %w[Alice Bob Carol] && observer.scores == [0, 0, 1] && observer.deaths == [0, 1, 0], 'surface discarded a late entrant or its scores')
  assert(observer.viewer == nil && observer.can_join && !observer.finished, 'eligible visitor has no Join game control')
  participant = game.surface_spec(replay, 'cArOl')
  assert(participant.viewer == 2 && !participant.can_join, 'admitted visitor is still an observer or can join twice')
  assert(!game.surface_spec(replay, nil).can_join && !game.surface_spec(replay, '').can_join, 'anonymous viewer can request admission')
  surface = GameSurfaces::DeathmatchSurface.new(observer)
  assert(surface.fields.last.label == 'Join game', 'adapter did not enable the actual join button')
  full = game.replay(fixture.session(players: ('A'..'H').to_a), [], repository)
  assert(!game.surface_spec(full, 'Dave').can_join, 'full match offered admission')
  events.concat((2..10).map { |id| fixture.event('dm_kill', "#{id}:2:1", id: id + 1) })
  finished = game.replay(session, events, repository)
  assert(game.surface_spec(finished, 'Dave').finished && !game.surface_spec(finished, 'Dave').can_join, 'finished match offered admission')
end

deathmatch_test('surface shortcuts report health, ammo, position, facing, opponents and scores') do
  replay = game.replay(fixture.session, [], repository)
  shortcuts = game.custom_game_shortcuts(replay, 'Alice')
  expected = [['g', [:control], 'progression'], ['h', [], 'health'], ['x', [], 'ammo'], ['x', [:shift], 'weapon'], ['b', [], 'coordinates'], ['z', [], 'facing'], ['v', [], 'targets'], ['s', [:shift], 'scores'], ['h', [:shift], 'hrtf']]
  assert(shortcuts.map { |s| [s.key, s.modifiers, s.action_name] } == expected, 'Deathmatch shortcuts conflict with the playfield controls')
  assert(shortcuts.all? { |s| s.kind == :surface }, 'game shortcut escaped focused surface handling')
  assert(game.custom_game_shortcuts(replay, 'Observer').map(&:action_name) == ['progression', 'scores', 'hrtf'], 'observer received personal combat shortcuts')
end

deathmatch_test('client factory passes the model and table transport to the realtime client') do
  Object.const_set(:FormTimer, Class.new) unless defined?(FormTimer)
  require_relative '../../../lib/deathmatch/client'
  constructor = GameRoomDeathmatch::Client.method(:new)
  captured = nil
  GameRoomDeathmatch::Client.define_singleton_method(:new) { |*args, **services| captured = [args, services]; :built }
  begin
    program = Object.new
    assert(game.build_client(program, transport: transport) == :built, 'model did not build the Deathmatch realtime client')
    assert(captured == [[program, game], {transport: transport}], 'client factory changed the constructor or transport contract')
  ensure
    GameRoomDeathmatch::Client.define_singleton_method(:new, constructor)
  end
end

deathmatch_test('authored rules compile to playable instructions and one row per control') do
  path = File.expand_path('../../../tools/data/rulebooks/deathmatch.json', __dir__)
  assert(File.file?(path), 'Deathmatch has no authored rulebook')
  source = JSON.parse(File.read(path, encoding: 'UTF-8'))
  assert(source['source'] == 'games/deathmatch.rb', 'authored rulebook targets the wrong model')
  sections = game.rule_sections
  assert(sections.map { |s| s.id.to_s } == source['sections'].map { |s| s['id'] }, 'compiled rule sections diverged from the authored source')
  source['sections'].zip(sections).each do |authored, compiled|
    assert(compiled.title == authored['title']['en'] && compiled.paragraphs == authored['paragraphs'].map { |p| p['en'] }, 'compiled rule text is stale')
  end
  assert(sections.last.id == :controls, 'controls are not the final authored chapter')
  controls = sections.last.paragraphs
  expected = ['W', 'Up arrow', 'S', 'Down arrow', 'A', 'D', 'J', 'Left arrow', 'L', 'Right arrow', 'U', 'O', 'Shift+U', 'Shift+O', 'Q', 'E', ',', 'K', 'Left Ctrl', 'Right Ctrl', 'Space', 'Mouse left', 'Mouse right', 'Left mouse button', 'R', 'Left Shift', 'Right Shift', 'Right mouse button', 'Mouse wheel up', 'Mouse wheel down', '[', ']', '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '=', 'M', '.', 'H', 'X', 'Shift+X', 'B', 'Z', 'V', 'Shift+S', 'Shift+H']
  assert(controls.map { |s| s.split(':', 2).first } == expected, 'a keyboard alias has no separate reference row')
  book = game.rule_book(options: game.default_options)
  assert(book.documents.map(&:id) == [:rules, :controls, :current_options], 'Deathmatch does not build the standard three rule documents')
  assert(book.documents.last.text.include?('Frags to win: 10'), 'current options omit the selected frag limit')
  text = book.documents.first.text
  assert(text.include?('The keys listed here are defaults') && text.include?('Ctrl+P') && text.include?('Key configuration'),
    'rules omit personal key configuration and default bindings')
  assert(text.include?('At least two players are needed to start') && text.include?('Join game') && text.include?('eight playing places'), 'rules omit starting, joining or capacity')
  assert(text.include?('chat') && text.include?('release'), 'rules omit chat isolation and fresh-input requirement')
  assert(text.include?("each team's members and frags in Team deathmatch") &&
    text.include?("Shift+S reads active players' frags and deaths in Deathmatch") &&
    text.include?('rounds won and lives left in Last Man Standing'), 'rules omit the mode-specific score readouts')
  assert(text.include?('distance in whole metres') && text.include?('followed by the words your position') &&
    text.include?('50 ammunition, 2 magazines.') && text.include?("Press Shift+X to hear only the selected weapon's name"),
    'rules omit the new distance, position, ammunition or weapon readouts')
  assert(text.include?('A new selection interrupts the previous name') && text.include?('Ctrl+P, the game speaks the weapon name and ammunition instead'),
    'rules omit weapon name interruption and the speech-preference fallback')
  assert(text.include?('one press turns exactly 1 degree') && text.include?('459 degrees per second') &&
    text.include?('after 0.12 seconds'), 'rules omit precise taps and accelerating hold')
  assert(text.include?('pauses the turn for 0.195 seconds') && text.include?('does not snap your aim'),
    'rules omit the brief keyboard aim brake without auto-aim')
  assert(text.include?('Easy, Normal, Hard, Insane or Impossible') && text.include?('Normal is selected by default') &&
    text.include?('separately for each new computer'), 'rules omit per-computer difficulty and the legacy default')
  assert(text.include?('target-lock signal') && text.include?('does not guarantee damage') &&
    text.include?('0.12 seconds'), 'rules omit target lock and accelerating enemy radar')
  assert(text.include?('muffled and quieter') && text.include?('keeps its pitch') &&
    text.include?('mouse stays captured'), 'rules omit death audio, heartbeat and dead mouse capture')
  assert(['500 Hz', '30%', '0.25 seconds', '0.3 seconds', '0.85 seconds at 49 health',
    '0.33 seconds at 1 health'].all? { |value| text.include?(value) }, 'rules omit life feedback timing and levels')
  assert(['Insane waits 0.5 seconds', 'Hard waits 1.2 seconds', 'every 0.6 seconds', '10% chance',
    'last 6 seconds', 'focus returns to the arena field immediately'].all? { |value| text.include?(value) },
    'rules omit bot profiles or the profession focus boundary')
  assert(text.include?('U or O keeps turning in 45-degree steps at about 185 degrees per second'),
    'rules incorrectly apply the faster hold to the unchanged U/O controls')
  assert(text.include?('Q turns to the next cardinal direction anticlockwise') &&
    text.include?('E turns to the next cardinal direction clockwise') &&
    text.include?('south is 180 degrees and west is 270 degrees'), 'rules omit absolute cardinal turns')
  assert(['90 degrees', '40 map units', 'up to 10 units', 'All qualifying opponents can be heard at once',
    'remain audible at 40 units', 'Rear pings are muffled', "replaces only that opponent's radar ping"].all? { |part| text.include?(part) },
    'rules omit independent radar voices, front/rear ranges, attenuation or per-target lock')
  assert(text.include?('once every 15 seconds') && text.include?('Death and respawn do not reset this wait'),
    'rules omit the locator cooldown')
  assert(controls.include?('Q: turn to the previous cardinal direction (anticlockwise).') &&
    controls.include?('E: turn to the next cardinal direction (clockwise).') &&
    controls.any? { |row| row.start_with?('V:') && row.include?('once every 15 seconds') },
    'control reference still describes the old cardinal or locator behaviour')
  assert(!text.include?('Q turns left by 90 degrees') && !text.include?('one press turns exactly 3 degrees') &&
    !text.include?('silent from 20 map units'), 'rules retain obsolete turning or radar claims')
end

deathmatch_test('independent replay rejects forged, malformed, reordered and duplicate kill records') do
  session = fixture.session
  first = fixture.event('dm_kill', '1:0:1')
  replay = game.replay(session, [first], repository)
  invalid_values = [nil, 1, '', '1:0:1', '0:1:0', '3:1:0', '02:1:0', '-2:1:0', '2:1:1', '2:2:0', '2:0:7', '2:8:0', '2:01:0', '2:1:0:extra', "2:1:0\n", '2' * 65]
  invalid_values.each do |value|
    event = fixture.event('dm_kill', value, id: 2)
    assert(game.replay(session, [first, event], repository).to_h == replay.to_h, "invalid kill survived independent replay: #{value.inspect}")
    context = fixture.context(kill: value)
    assert(game.automatic_action(replay, 'Alice', context: context) == nil, 'malformed kill was scheduled')
    assert(game.action_for({'kind' => 'command', 'action' => 'dm_kill', 'kill' => value}, replay, 'Alice', context: context) == [:invalid, nil], 'malformed kill was planned')
  end
  valid = fixture.event('dm_kill', '2:1:0', id: 2)
  forged = valid.merge('__insertion_user' => 'Mallory', 'actor' => 'Alice')
  ignored = [forged, valid.merge('action' => 'pong_point')]
  assert(game.replay(session, [first] + ignored, repository).to_h == replay.to_h, 'forged author or unrelated action changed scores')
  selection = {'kind' => 'command', 'action' => 'dm_kill', 'kill' => '2:1:0'}
  assert(game.action_for(selection, replay, 'Alice', context: fixture.context(kill: '2:0:1')) == [:invalid, nil], 'kill bypassed exact local confirmation')
  assert(game.action_for(selection, replay, 'Bob', context: fixture.context(kill: '2:1:0')) == [:invalid, nil], 'guest became the durable-score authority')
  after = game.replay(session, [first, valid, valid], repository)
  assert(after.state[:scores] == [1, 1] && after.state[:deaths] == [1, 1] && after.accepted_events == [first, valid], 'duplicate kill was counted twice')
  unchanged = Marshal.dump(after)
  game.replay(session, [first, valid, fixture.event('dm_join', 'Carol', id: 3), fixture.event('dm_kill', '3:2:0', id: 4)], repository)
  assert(Marshal.dump(after) == unchanged, 'new replay mutated earlier score arrays')
end

deathmatch_test('historical authority remains valid after a table-owner handover') do
  session = fixture.session.merge('__table_owner' => 'Observer')
  events = [fixture.event('dm_join', 'Carol'), fixture.event('dm_kill', '1:2:0', id: 2,
    author: 'Observer', actor: 'Alice', owner: 'Observer', controller: true)]
  replay = game.replay(session, events, repository)
  assert(replay.players == %w[Alice Bob Carol] && replay.state[:scores] == [0, 0, 1], 'new owner invalidated previously authenticated history')
  assert(replay.state[:owner] == 'Observer', 'current owner was not exposed to the client')
  context = fixture.context(owner: 'Observer', join: 'Dave')
  actor = game.automatic_actor(replay, 'Observer', table_owner: 'Observer')
  assert(game.automatic_action(replay, actor, context: context)&.[]('action') == 'dm_join', 'observer owner lost late-join authority after handover')
  assert(game.automatic_action(replay, 'Alice', context: fixture.context(join: 'Dave')) == nil, 'old owner can still admit players')
  late_old_owner = fixture.event('dm_join', 'Dave', id: 3, owner: 'Observer')
  assert(game.replay(session, events + [late_old_owner], repository).to_h == replay.to_h, 'old owner forged a post-handover join')
end

deathmatch_test('unchanged LiveSessions record validator accepts host-controlled admission but not visitor publication') do
  require_relative '../../../lib/live_session_store'
  record = GameRoomLiveSessionStore::Record
  started = record.new(sequence: 1, sender: 'Alice', packet: {'kind' => 'game_started', 'actor' => 'Alice',
    'data' => {'session_id' => 7, 'game' => 'deathmatch', 'players' => %w[Bob Carol], 'options' => '{}', 'created_at' => 100}})
  validator = GameRoomLiveSessionStore::RecordValidator.new
  assert(validator.accept(started, owner: 'Alice', ledger: nil), 'valid observer-owner match start was refused by the real validator')
  data = {'session_id' => 7, 'sequence' => 0, 'controller' => true,
    'events' => [{'action' => 'dm_join', 'value' => 'Dave', 'move_id' => 'deathmatch-join-test'}]}
  packet = {'kind' => 'game_action', 'actor' => 'Bob', 'data' => data}
  assert(validator.accept(record.new(sequence: 2, sender: 'Alice', packet: packet), owner: 'Alice', ledger: nil), 'existing host controller route cannot store dm_join')
  assert(!validator.accept(record.new(sequence: 2, sender: 'Dave', packet: packet), owner: 'Alice', ledger: nil), 'visitor forged the host controller route')
  visitor = packet.merge('actor' => 'Dave', 'data' => data.merge('controller' => false))
  assert(!validator.accept(record.new(sequence: 2, sender: 'Dave', packet: visitor), owner: 'Alice', ledger: nil), 'visitor published against an immutable start roster')
end

deathmatch_test('display names and history normalize binary source strings without changing identities') do
  name = 'Żaneta'.b
  session = fixture.session(players: [name, 'Bob'])
  replay = game.replay(session, [fixture.event('dm_kill', '1:0:1')], repository)
  displayed = game.surface_spec(replay, 'Watcher').players.first
  assert(displayed.encoding == Encoding::UTF_8 && displayed == 'Żaneta', 'binary player name reached the native surface')
  assert(replay.players.first == name && replay.players.first.encoding == Encoding::ASCII_8BIT, 'presentation normalization changed a player identifier')
  assert(replay.history.all? { |entry| entry.text.encoding == Encoding::UTF_8 && entry.text.valid_encoding? }, 'binary player name broke history encoding')
end

deathmatch_test('real engine kill IDs feed durable scoring after a late join') do
  require_relative '../../../lib/deathmatch/engine'
  session = fixture.session
  events = [fixture.event('dm_join', 'Carol')]
  replay = game.replay(session, events, repository)
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  assert(engine.add_player == 2, 'real engine did not allocate the admitted replay seat')
  engine.players.each_with_index do |player, seat|
    player.x, player.y, player.angle = 4.0 + seat * 10, 4.0, 0.0
    player.shield_left = 0.0
  end
  engine.players[2].x, engine.players[2].y = 4.0, 8.0
  14.times do |hit|
    assert(engine.command(0, 'fire'), 'real engine refused a spaced kill shot')
    assert(engine.players[2].health == 100 - 7 * (hit + 1) && engine.drain_kills.empty?, 'full-health late entrant died before fifteen hits')
    engine.step(0.16)
  end
  assert(engine.players[2].health == 2, 'fourteen hits did not leave two health')
  assert(engine.command(0, 'fire') && engine.players[0].ammo == 35, 'fifteenth hit did not consume the lethal round')
  kills = engine.drain_kills
  assert(kills == [{id: 1, killer: 0, victim: 2}], 'engine sequence or late-join seat indexes differ from the adapter contract')
  kill = kills.first
  context = fixture.context(kill: "#{kill[:id]}:#{kill[:killer]}:#{kill[:victim]}")
  selection = game.automatic_action(replay, 'Alice', context: context)
  status, plan = game.action_for(selection, replay, 'Alice', context: context)
  assert(status == :ok, 'real engine result was refused by normal action validation')
  Session.name = 'Alice'
  events.concat(repository.append_events(session: session, sequence: events.length, events: plan.events))
  replay = game.replay(session, events, repository)
  assert(replay.state[:scores] == engine.players.map(&:kills) && replay.state[:deaths] == engine.players.map(&:deaths), 'durable replay differs from the engine result')
  rebuilt = GameRoomDeathmatch::Engine.new(player_count: replay.players.length, scores: replay.state[:scores],
    deaths: replay.state[:deaths], kill_sequence: replay.state[:kill_sequence])
  assert(rebuilt.kill_sequence == 1 && rebuilt.players.map(&:kills) == [1, 0, 0], 'client cannot restore the engine from durable state')
end

puts "Deathmatch rules: #{$deathmatch_tests} tests, #{$deathmatch_assertions} assertions passed."
