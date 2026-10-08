# encoding: UTF-8
require 'json'
def _(text); text; end
require_relative '../../../games/base'
require_relative '../../../lib/game_repository'
require_relative '../../../games/deathmatch'
require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/bot'
require_relative '../../support/deathmatch_rules'
require_relative '../../support/deathmatch_audio'
GameRoomTestLocalization.use_language('en') if defined?(BinaryRulesLoad)

def assert(condition, message)
  raise message unless condition
end

game = GameRoomGames::Deathmatch.new
fixture = DeathmatchRulesTest
repository = GameRepository.new(nil, transport: fixture::Transport.new)
team_options = ->(players, seats) { {'mode' => 'team', 'frag_limit' => 5, 'team_seats' => seats, 'team_players' => players} }

modes = game.effective_option_definitions.find { |definition| definition.key == 'mode' }.choices.map(&:value)
assert(modes == %w[deathmatch team lms], "Team deathmatch is not offered as a table mode: #{modes.inspect}")
assert(game.team_size({'mode' => 'deathmatch'}, player_count: 4) == 0, 'free-for-all asked for team selection')
assert(game.team_size({'mode' => 'team'}, player_count: 4) == 2 && game.team_size({'mode' => 'team'}, player_count: 6) == 3,
  'even team rosters do not use the shared two-team selection form')
assert(game.team_size({'mode' => 'team'}, player_count: 3) == 0, 'odd roster was forced through an impossible equal-team form')
players = %w[Alice Bob Carol Dave]
options = game.with_team_assignment({'mode' => 'team', 'frag_limit' => 5}, players: players, seats: [0, 0, 1, 1])
assert(game.validation_error(options, player_count: 4).nil?, 'valid team options were rejected')
assert(game.prepared_team_assignment(options, players: players)&.seats_for(players) == [0, 0, 1, 1], 'team choice was not stored for the start')
puts 'PASS team options: Team deathmatch mode and the shared equal-team form for even rosters'

session = fixture.session(players: players, options: options)
replay = game.replay(session, [], repository)
assert(replay.state[:teams] == [0, 0, 1, 1], "replay lost the chosen teams: #{replay.state[:teams].inspect}")
assert(game.replay(fixture.session(players: players, options: {'mode' => 'deathmatch'}), [], repository).state[:teams].nil?,
  'free-for-all replay gained teams')
friendly = game.replay(session, [fixture.event('dm_kill', '1:0:1')], repository)
assert(friendly.state[:scores] == [0, 0, 0, 0] && friendly.state[:kill_sequence] == 0, 'a teammate kill was scored')
events = []
4.times { |index| events << fixture.event('dm_kill', "#{index + 1}:#{index.even? ? 0 : 1}:2", id: index + 1) }
partial = game.replay(session, events, repository)
assert(!partial.finished? && partial.state[:scores] == [2, 2, 0, 0], 'team frags were not counted per player')
assert(partial.history.last.text.include?('Team 1 frags: 4'), "kill history omits the team total: #{partial.history.last.text}")
events << fixture.event('dm_kill', '5:1:3', id: 5)
won = game.replay(session, events, repository)
assert(won.finished? && won.winner == 'team:0', "team did not win at the combined frag limit: #{won.winner.inspect}")
assert(won.history.last.kind == :result && won.history.last.actor == 'team:0' &&
  won.history.last.text == 'Team 1 (Alice, Bob) won the game.', "team result is not attributed: #{won.history.last.to_h}")
assert(game.result_text(won) == 'Team 1 (Alice, Bob) won the game.', 'team result text is wrong')
assert(game.bot_reward(won, 'Alice') == 1.0 && game.bot_reward(won, 'bob') == 1.0 &&
  game.bot_reward(won, 'Carol') == -1.0 && game.bot_reward(won, 'Dave') == -1.0, 'winning teammates got a losing result cue')
assert(game.participant_scores(won) == {'Alice' => 2, 'Bob' => 3, 'Carol' => 0, 'Dave' => 0}, 'personal frags disappeared')
assert(game.team_assignment(won.state[:options], players: won.players)&.team_number_for('Carol') == 2, 'users list omits the team')
ffa = game.replay(fixture.session(players: players, options: {'mode' => 'deathmatch', 'frag_limit' => 5}), events, repository)
assert(ffa.state[:scores] == [2, 3, 0, 0] && !ffa.finished?, 'free-for-all started using team totals')
puts 'PASS team scoring: teammate kills rejected, combined frag limit, team winner, result cue and personal frags'

odd = %w[Alice Bob Carol]
odd_session = fixture.session(players: odd, options: {'mode' => 'team', 'frag_limit' => 5})
odd_replay = game.replay(odd_session, [], repository)
assert(odd_replay.state[:teams] == [0, 1, 0], "odd roster was not split as evenly as possible: #{odd_replay.state[:teams].inspect}")
joined = game.replay(odd_session, [fixture.event('dm_join', 'Dave')], repository)
assert(joined.state[:teams] == [0, 1, 0, 1], "late entrant did not join the smaller team: #{joined.state[:teams].inspect}")
chosen = fixture.session(players: players, options: team_options.call(players, [1, 0, 0, 1]))
late = game.replay(chosen, [fixture.event('dm_join', 'Eve'), fixture.event('dm_join', 'Frank', id: 2)], repository)
assert(late.state[:teams] == [1, 0, 0, 1, 0, 1], "late entrants changed chosen teams or unbalanced them: #{late.state[:teams].inspect}")
stale_players = %w[Alice Bob Carol Dave Eve Frank]
stale = team_options.call(stale_players, [0, 0, 0, 1, 1, 1])
odd_stale = game.replay(fixture.session(players: %w[Alice Bob Carol], options: stale), [], repository)
assert(odd_stale.state[:teams] == [0, 1, 0], "a stale saved roster made one odd-sized team: #{odd_stale.state[:teams].inspect}")
subset = game.replay(fixture.session(players: %w[Alice Bob Dave], options: stale), [fixture.event('dm_join', 'Carol')], repository)
assert(subset.state[:teams] == [0, 1, 0, 1], "a stale saved seat put a late entrant on the larger team: #{subset.state[:teams].inspect}")
uneven = game.replay(fixture.session(players: players, options: team_options.call(players, [0, 0, 0, 1])), [], repository)
assert(uneven.state[:teams] == [0, 1, 0, 1], "unequal saved teams were honoured: #{uneven.state[:teams].inspect}")
puts 'PASS team roster: odd rosters and late entrants are balanced without changing chosen teams; stale saved teams ignored'

engine = GameRoomDeathmatch::Engine.new(player_count: 3)
assert(engine.assign_teams([0, 0, 1]), 'engine refused valid teams')
assert(!engine.assign_teams([0, 2, 1]) && !engine.assign_teams([0, 1]) && engine.teams == [0, 0, 1], 'engine accepted malformed teams')
engine.players.each_with_index do |player, seat|
  player.x, player.y, player.angle, player.shield_left = 4.0, 4.0 + seat * 3, 0.0, 0.0
end
assert(engine.command(0, 'fire'), 'shot was refused')
assert(engine.players[1].health == 100, 'a teammate took damage')
assert(engine.players[2].health == 93, 'the shot did not pass through the teammate to the opponent')
engine.players[2].y = 30.0
engine.step(0.2)
assert(engine.command(0, 'fire') && engine.players[1].health == 100, 'a lone teammate in the line of fire was hurt')
engine.assign_teams(nil)
engine.step(0.2)
engine.command(0, 'fire')
assert(engine.players[1].health == 93, 'free-for-all players stopped blocking and taking shots')
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.assign_teams([0, 0])
engine.players.each_with_index { |player, seat| player.x, player.y, player.angle, player.shield_left, player.health = 4.0, 4.0 + seat * 2, 0.0, 0.0, 7 }
engine.command(0, 'fire')
assert(engine.players[1].health == 7 && engine.drain_kills.empty?, 'a teammate could still be killed')
puts 'PASS team combat: shots pass through teammates and hit the opponent behind; free-for-all unchanged'

engine = GameRoomDeathmatch::Engine.new(player_count: 3)
engine.assign_teams([0, 0, 1])
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4.0, 4.0, 20.0
engine.players[1].x, engine.players[1].y = 4.0, 7.0
engine.players[2].x, engine.players[2].y = 4.0, 10.0
rows = engine.snapshot['p']
assert(GameRoomDeathmatch::Engine.target_on_radar(rows, 0, teams: [0, 0, 1]) == 2, 'enemy radar locked onto a teammate')
assert(GameRoomDeathmatch::Engine.target_on_radar(rows, 0, teams: [0, 0, 1], allies: true) == 1, 'friend radar missed the teammate')
assert(GameRoomDeathmatch::Engine.target_on_radar(rows, 0) == 1, 'free-for-all radar changed')
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { 0.0 })
audio.load
audio.teams = [0, 0, 1]
audio.update(rows && engine.snapshot.merge('fx' => []), viewer: 0, paused: false)
voice = ->(asset) { program.sounds.find { |id, _, _| id == asset }&.last }
enemy, friend, neutral = voice.call('deathmatch_locate'), voice.call('deathmatch_radar_friend'), voice.call('deathmatch_radar')
assert(enemy&.playing? && enemy.volume > 0, 'team mode does not ping the opponent with the original enemy ping')
assert(friend&.playing? && friend.volume > 0 && friend.volume > enemy.volume, 'team mode does not ping the nearer teammate with the friend ping')
assert(neutral.nil?, 'team mode eagerly allocates the neutral free-for-all ping')
audio.silence
assert(!enemy.playing? && !friend.playing?, 'silence left team pings playing')
audio.teams = nil
audio.update(engine.snapshot.merge('fx' => []), viewer: 0, paused: false)
neutral = voice.call('deathmatch_radar')
assert(neutral.playing? && !friend.playing? && !enemy.playing?, 'free-for-all did not return to the neutral ping')
audio.close
assert([enemy, friend, neutral].all?(&:closed), 'team radar voices leaked after close')
assert(GameRoomDeathmatch::Audio::ASSETS.include?('deathmatch_radar_friend'), 'friend ping is not a declared asset')
puts 'PASS team radar: enemy ping for opponents, friend ping for teammates, neutral ping in free-for-all'

engine = GameRoomDeathmatch::Engine.new(player_count: 3)
engine.assign_teams([0, 0, 1])
engine.players.each { |player| player.shield_left = 0.0 }
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4.0, 4.0, 90.0
engine.players[1].x, engine.players[1].y = 6.0, 4.0
engine.players[2].x, engine.players[2].y = 4.0, 14.0
bot = GameRoomDeathmatch::Bot.new(0)
angles = 40.times.map { engine.step(0.02, inputs: {0 => bot.input(engine, 0.02)}); engine.players[0].angle }
assert(engine.players[1].health == 100, 'a bot shot its teammate')
assert((angles.last - 0.0).abs < 10 || (angles.last - 360.0).abs < 10, "bot did not turn toward the opponent: #{angles.last}")
puts 'PASS team bots: bots ignore teammates and aim at opponents'

require_relative '../../support/ui'
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_surfaces/deathmatch_surface'
spec = game.surface_spec(partial, 'Alice')
assert(spec.teams == [0, 0, 1, 1], 'surface did not receive the teams')
surface = GameSurfaces::DeathmatchSurface.new(spec)
spoken = []
surface.define_singleton_method(:speak) { |text| spoken << text }
located = []
surface.on_deathmatch_command = ->(command, *args) { located << [command, *args] }
state = {'p' => [[4.0, 4.0, 0.0, 100], [4.0, 5.0, 0.0, 100], [4.0, 9.0, 0.0, 100], [4.0, 20.0, 0.0, 100]]}
surface.instance_variable_set(:@snapshot, state)
surface.handle_command('targets')
assert(located == [['locate', 2]] && spoken.last.start_with?('Carol'), "V located a teammate: #{located.inspect} #{spoken.inspect}")
surface.handle_command('scores')
assert(spoken.last == 'Team 1: Alice, Bob, 4 kills. Team 2: Carol, Dave, 0 kills.', "Shift+S omits team totals: #{spoken.last}")
puts 'PASS team surface: V finds only opponents and Shift+S reads only team members and totals'
