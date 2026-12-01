# encoding: UTF-8
def _(text); text; end
def n_(singular, plural, count); count == 1 ? singular : plural; end

require_relative '../../../games/darts'
require_relative '../../../lib/table_variant'
require_relative '../../support/sequence_random'

module Session
  def self.name; 'Alice'; end
end

def assert(value, message)
  raise message unless value
end

class DartsRepository
  def players_for(session); session.fetch('__players'); end
  def actor_of(event, _session); event.fetch('actor'); end
  def event_id(event); event.fetch('__id'); end
end

def darts_session(game, players: %w[Alice Bob], options: {})
  {'__players' => players, '__table_owner' => 'Alice', '__insertion_user' => 'Alice',
    'options' => JSON.generate(game.default_options.merge(options))}
end

def darts_event(action, value, actor:, id:, author: actor)
  {'__id' => id, '__insertion_user' => author, 'actor' => actor, 'action' => action, 'value' => value}
end

def throw_value(index, x, y, time = 1_000, automatic = false)
  [index, x, y, time, automatic ? 'a' : 'm'].join(':')
end

game = GameRoomGames::Darts.new
repo = DartsRepository.new

assert(game.id == 'darts' && game.minimum_players == 1 && game.maximum_players == 8, 'Darts identity or roster limits changed')
assert(game.supports_bots? && game.background_client? && game.audio_game?, 'Darts lacks its declared runtime capabilities')
assert(!game.standard_round_end_sound?, 'Darts plays the generic round cue on top of its serialized cue')
assert(game.paced_event_presentation?, 'Darts bot turns can overtake the audible throw presentation')
assert(game.default_options == {'mode'=>'game', 'difficulty'=>'normal', 'rounds'=>3, 'progressive'=>false,
  'time_limit'=>10, 'timeout_result'=>'auto', 'bot_delay'=>1}, 'Darts defaults changed')
locked_program = Object.new
locked_choices = game.personal_option_editor_definitions(locked_program, {}, creating_table:true)
  .find { |definition| definition.key == 'difficulty' }.choices.map(&:value)
assert(locked_choices == %w[easy normal hard], 'a new account can create a locked advanced Darts table')
existing_choices = game.personal_option_editor_definitions(locked_program, {'difficulty'=>'expert'}, creating_table:false)
  .find { |definition| definition.key == 'difficulty' }.choices.map(&:value)
assert(existing_choices == %w[easy normal hard expert], 'editing a joined advanced table discarded its difficulty')
unlocked_program = Object.new
unlocked_program.define_singleton_method(:darts_preferences) do
  {'locator_sound'=>'round', 'public_rankings'=>false, 'unlocked_difficulty'=>'legendary', 'unlocked_account'=>'Alice'}
end
unlocked_program.singleton_class.send(:private, :darts_preferences)
unlocked_choices = game.personal_option_editor_definitions(unlocked_program, {}, creating_table:true)
  .find { |definition| definition.key == 'difficulty' }.choices.map(&:value)
assert(unlocked_choices == GameRoomDarts::Difficulty::IDS,
  'a locally unlocked account cannot create all advanced Darts tables')
assert(game.normalize_options('difficulty'=>'legendary')['difficulty'] == 'legendary',
  'canonical replay rejected a higher difficulty selected by another host')
assert(game.options_error(game.default_options.merge('mode'=>'training'), player_count: 2), 'multiplayer training was accepted')
assert(game.options_error(game.default_options.merge('mode'=>'training'), player_count: 1) == nil, 'solo training was rejected')
assert(game.notification_variant(game.default_options.merge('rounds'=>1)).include?('1 round'),
  'one-round table notification uses a plural English label')
assert(game.notification_variant(game.default_options.merge('rounds'=>3)).include?('3 rounds'),
  'multi-round table notification uses a singular English label')
notification_options = game.default_options.merge('time_limit'=>5, 'timeout_result'=>'zero')
notification_payload = GameRoomTableVariant.payload(game, JSON.generate(notification_options))
assert(notification_payload['options']['timeout_result'] == 'zero' &&
  GameRoomTableVariant.text(game, notification_payload).include?('Score zero points'),
  'Darts notifications hide what happens when throw time runs out')
assert(game.training_position_text(1_000, 0) == 'right' &&
  !game.training_position_text(1_000, 0).include?('point'),
  'training cursor speech still exposes a score instead of only its sector')

session = darts_session(game, options: {'rounds'=>1})
start = darts_event('darts_start', 'a' * 32, actor: 'Alice', id: 1)
opening = game.replay(session, [], repo)
assert(opening.state[:phase] == :opening && opening.current_player == nil, 'game pretended to start without a durable seed')
started = game.replay(session, [start], repo)
assert(started.state[:phase] == :playing && started.current_player == 'Alice' && started.state[:seed] == 'a' * 32,
  'durable seed did not start the match')
assert(game.throw_prompt_text(started) == 'Round 1 throw 1', 'Darts does not expose the concise round and throw prompt')
assert(game.surface_spec(started, 'Alice').header == 'Round 1 throw 1 player Alice',
  'active Darts playfield does not identify the current player')
assert(game.surface_spec(started, 'Watcher').header == 'Round 1 throw 1 player Alice',
  'observed Darts playfield does not identify the current player')
own_turn = game.game_shortcuts(started, 'Alice').find { |shortcut| shortcut.key == 't' }
observed_turn = game.game_shortcuts(started, 'Watcher').find { |shortcut| shortcut.key == 't' }
assert(own_turn&.message == 'It is your turn.' && observed_turn&.message == "It is Alice's turn.",
  'T does not identify the current Darts player before aiming begins')
stage = game.event_presentation_stages({'action'=>'darts_throw'}, repo, started, started, 'Alice').first
assert(stage[:wait_for_client] && stage[:wait_for_sounds], 'Darts throw did not join the shared presentation queue')

events = [start]
3.times do |index|
  events << darts_event('darts_throw', throw_value(index, 0, 0), actor: 'Alice', id: events.length + 1)
end
after_alice = game.replay(session, events, repo)
assert(after_alice.current_player == 'Bob' && after_alice.state.values_at(:round, :dart, :throw_index) == [1, 1, 3],
  'a normal turn did not contain exactly three darts')
3.times do |offset|
  events << darts_event('darts_throw', throw_value(3 + offset, 0, 0), actor: 'Bob', id: events.length + 1)
end
tied = game.replay(session, events, repo)
assert(tied.state[:phase] == :tiebreak && tied.current_player == 'Alice' && tied.state[:scores] == {'Alice'=>300, 'Bob'=>300},
  'equal match totals did not enter a sudden-death tie-break')
assert(game.describe_event(events.last, repo, tied, 'Observer').last == 'Tie-break 1: one dart each for Alice, Bob.',
  'Spectators and competitors must both hear who plays the tie-break after the score of the last dart')
assert(game.surface_spec(tied, 'Bob').header == 'Tie-break 1. Alice to throw.' && game.throw_prompt_text(tied) == 'Your turn.',
  'The first sudden-death throw was presented as an ordinary round')

events << darts_event('darts_throw', throw_value(6, 800, 0), actor: 'Alice', id: events.length + 1)
one_tiebreak_dart = game.replay(session, events, repo)
assert(one_tiebreak_dart.current_player == 'Bob' && one_tiebreak_dart.state[:tiebreak_index] == 1,
  'first tied player received more than one tie-break dart')
assert(one_tiebreak_dart.state[:scores] == {'Alice'=>300, 'Bob'=>300}, 'tie-break dart polluted the ranked match total')
repeat_event = darts_event('darts_throw', throw_value(7, 800, 0), actor: 'Bob', id: events.length + 1)
second_tie = game.replay(session, events + [repeat_event], repo)
assert(game.describe_event(repeat_event, repo, second_tie, 'Alice').last == 'Tie-break 2: one dart each for Alice, Bob.' &&
  game.surface_spec(second_tie, 'Observer').header == 'Tie-break 2. Alice to throw.',
  'Repeating a drawn tie-break did not identify the new extra round')
events << darts_event('darts_throw', throw_value(7, 1_000, 1_000), actor: 'Bob', id: events.length + 1)
finished = game.replay(session, events, repo)
assert(finished.winner == 'Alice' && finished.finished?, 'one-dart sudden death did not resolve the tie')
final_entries = finished.history.last(2)
assert(final_entries.map(&:kind) == [:final_scores, :result] &&
  final_entries.first.text == 'Scores: Alice: 300; Bob: 300.' &&
  final_entries.last.text == 'Alice won the game.',
  'multiplayer Darts did not store final scores and the winner as separate history entries')
assert(game.describe_event(events.last, repo, finished, 'Bob').last == final_entries.first.text &&
  game.result_text(finished) == final_entries.last.text,
  'multiplayer Darts does not present final scores before the separate winner announcement')
assert(game.surface_spec(finished, 'Alice') == nil, 'finished Darts retained an actionless playfield button')
assert(finished.state[:throws]['Alice'].last[:tiebreak] && finished.state[:throws]['Bob'].last[:tiebreak],
  'tie-break darts cannot be separated from ordinary ranking throws')

# A new published dart must validate only its suffix, without skipping any
# check after a replacement of an earlier throw or a change of authority.
native_repo = DartsRepository.new
native_repo.define_singleton_method(:replay_authentication_identity) { self }
sealed = ->(rows) { GameRoomSnapshot::EventLog.from_owned(Marshal.load(Marshal.dump(rows))) }
game.replay(session, sealed.call(events.take(events.length - 1)), native_repo)
native = sealed.call(events)
parses = 0
trace = TracePoint.new(:call) { |event| parses += 1 if event.self.equal?(game) && event.method_id == :parse_throw }
projected = trace.enable { game.replay(session, native, native_repo) }
assert(projected == finished && parses == 1, 'Appending one dart replayed past throws or changed the score')
projected.state[:scores]['Alice'] = -5
assert(trace.enable { game.replay(session, native, native_repo) } == finished && parses == 1,
  'An unchanged log replayed old throws or exposed a mutable cached score')
corrected = events.dup
corrected[1] = corrected[1].merge('value'=>throw_value(0, 900, 0))
assert(game.replay(session, sealed.call(corrected), native_repo) == game.replay(session, corrected, repo),
  'A correction in the middle reused the old result')
transferred = session.merge('__table_owner'=>'Carol')
assert(game.replay(transferred, native, native_repo) == game.replay(transferred, events, repo),
  'An old start was authenticated with the wrong table owner')
assert(game.round_timing_event_ids(tied, repository: repo).first == events[6]['__id'] &&
  game.round_timing_event_ids(second_tie, repository: repo).first == repeat_event['__id'],
  'The clock for a tie-break restarted at the wrong throw')

malformed = [
  darts_event('darts_throw', throw_value(0, 0, 0), actor: 'Bob', id: 2),
  darts_event('darts_throw', throw_value(1, 1_001, 0), actor: 'Alice', id: 3),
  darts_event('darts_throw', '0:0:0:1000:x', actor: 'Alice', id: 4)
]
assert(game.replay(session, [start] + malformed, repo).accepted_events == [start], 'wrong actor or malformed throw changed replay')

context = GameRoomGames::ActionContext.new(table_owner: 'Alice', local_data: {'darts_throw'=>throw_value(0, 100, -100)})
status, plan = game.action_for({'kind'=>'darts', 'action'=>'throw', 'value'=>throw_value(0, 100, -100)}, started, 'Alice', context: context)
assert(status == :ok && plan.events.first.value == throw_value(0, 100, -100), 'confirmed local throw did not produce one durable event')
assert(game.action_for({'kind'=>'darts', 'action'=>'throw', 'value'=>throw_value(0, 101, -100)}, started, 'Alice', context: context) == [:invalid, nil],
  'a different coordinate bypassed local confirmation')

bot_session = darts_session(game, players: ['bot:1:1'], options: {'rounds'=>1})
bot_started = game.replay(bot_session, [start.merge('actor'=>'bot:1:1')], repo)
random = GameRoomRandom::SequenceSource.new([500, 500, 500])
bot_context = GameRoomGames::ActionContext.new(table_owner: 'Alice', random_source: random)
actions = game.legal_actions(bot_started, 'bot:1:1', context: bot_context)
status, plan = game.action_for(actions.first, bot_started, 'bot:1:1', context: bot_context)
assert(status == :ok && plan.events.first.value.bytesize <= 64, 'bot did not use the ordinary bounded action path')

solo_session = darts_session(game, players: ['Alice'], options: {'rounds'=>1})
solo_events = [start]
3.times do |index|
  solo_events << darts_event('darts_throw', throw_value(index, 0, 0), actor: 'Alice', id: index + 2)
end
solo = game.replay(solo_session, solo_events, repo)
solo_result = solo.history.select { |entry| entry.kind == :result }
assert(solo.finished? && solo_result.length == 1 && solo_result.first.text.include?('completed the game') &&
  solo_result.first.text.include?('300 points') && solo_result.first.text == game.result_text(solo) &&
  !solo_result.first.text.include?('won the game') && solo.history.none? { |entry| entry.kind == :final_scores },
  'solo history omitted the final score or says that the only player won against themselves')
assert(game.send(:final_scores_text, %w[Postukujacy Milczacy Strzelajacy1],
  {'Postukujacy'=>143, 'Milczacy'=>555, 'Strzelajacy1'=>20}) ==
  'Scores: Milczacy: 555; Postukujacy: 143; Strzelajacy1: 20.',
  'final Darts scores do not use the shared descending score format')
assert(game.result_text(solo).include?('completed the game'),
  'removing the solo winner entry also removed the useful completion result')

assert(GameRoomDarts::Scoring.points(0, 0) == 100, 'centre does not score 100')
radial_scores = [100, 300, 600, 900, 1_000].map { |radius| GameRoomDarts::Scoring.points(radius, 0) }
assert(radial_scores.each_cons(2).all? { |closer, farther| closer > farther },
  'radial score does not fall continuously with distance')
assert(radial_scores.uniq.length == radial_scores.length && radial_scores.last == 1,
  'inside-board scoring still collapses hits into broad 25-point zones')
assert((0..1_000).step(10).map { |radius| GameRoomDarts::Scoring.points(radius, 0) }.uniq.length > 50,
  'Darts exposes too few distinct distance scores')
assert(GameRoomDarts::Scoring.points(1_000, 1_000).zero?, 'outside square corner did not miss the circular board')
one_point_replay = game.replay(session, [start,
  darts_event('darts_throw', throw_value(0, 1_000, 0), actor: 'Alice', id: 2)], repo)
assert(one_point_replay.history.last.text.include?('1 point.'), 'a one-point throw uses a plural English announcement')
assert(game.result_sound_cue(before_replay: nil, after_replay: finished, viewer: 'Alice', default_cue: 'win_party') == nil,
  'the shared presenter can reveal the result before the delayed impact')

source = File.read(File.expand_path('../../../lib/darts/client.rb', __dir__), encoding: 'UTF-8')
assert(!source.match?(/speech_stop|NVDA|screenreader.*(?:off|disable)/i), 'ordinary Darts aiming changes global screen-reader speech')
assert(source.include?('announce_training_position'), 'training has no explicit spoken-position path')

puts 'PASS Darts rules: ordinary triples, one-dart tie-breaks, validation, bots, scoring and speech boundary'
