require_relative '../../support/session_runner'
require_relative '../../../games/catalog'
require_relative '../../../lib/tournaments/ordinary_match_results'
require_relative '../../../lib/tournaments/standings_ranking'
include GameRoomTest::Assertions

game = GameRoomGames::CATALOG.build('deathmatch')
assert(game.session_runner? && game.background_client?, 'Deathmatch lost its native realtime event runner')
assert_equal(:realtime, game.tournament_execution_kind)
assert(GameRoomGames::CATALOG.tournament_ids.include?('deathmatch'), 'Deathmatch not offered for tournaments')
assert_equal([], game.tournament_capabilities(options: {'frag_limit'=>0})[:player_counts])
assert_equal([4], game.tournament_capabilities(options: {'mode'=>'team'})[:player_counts])
%w[deathmatch lms hill].each do |mode|
  assert_equal((2..8).to_a, game.tournament_capabilities(options: {'mode'=>mode})[:player_counts])
end

marker = {'publication_ref'=>{'author'=>'alice','publication_key'=>'dm-test'}, 'schedule_id'=>'a'*64, 'match_id'=>'b'*64,'leg'=>1}
%w[deathmatch team lms hill].each do |mode|
  users = mode == 'team' ? %w[Alice Bob Carol Dave] : %w[Alice Bob Carol]
  options = game.normalize_options('mode'=>mode,'map'=>'arena','round_limit'=>5,'team_frag_limit'=>5)
  options = game.with_team_assignment(options, players: users, seats: [0,1,0,1]) if mode == 'team'
  h = NativeRoomHarness.new(game: game, users: users, options: options, tournament_match: marker)
  h.start
  assert_equal(marker, h.session['__tournament_match'])
  replay = h.replay('Alice')
  assert_equal(nil, game.join_choice(replay, 'Eve'))
  assert_equal(nil, game.departure_action(replay, ['Alice']))
  persons = users.each_with_index.map do |name, seat|
    row = {'account'=>name.downcase,'username'=>name,'seat'=>seat}
    row['team'] = seat.even? ? 'pair-a' : 'pair-b' if mode == 'team'
    row
  end
  binding = {'schedule_id'=>'dm-schedule','match_id'=>'match-1','leg'=>1,'table'=>h.table.slice('__id','__live_session_id'),
    'session_id'=>h.session['__id'], 'game_id'=>game.id, 'options'=>options, 'players'=>persons}
  read = ->(user) { h.as(user) { GameRoomTournaments::OrdinaryMatchResults.read(repository:h.repositories.fetch(user),
    registry:GameRoomGames::CATALOG,transport:h.transports.fetch(user),table:h.table,binding:binding) } }
  assert_equal(nil, read.call('Alice'))
  send_action = ->(action, value) do
    field = case action
    when 'dm_kill' then 'kill'
    when 'dm_hill' then 'hill'
    else 'round'
    end
    context = GameRoomGames::ActionContext.new(table_owner:'Alice',local_data:{action.sub('dm_','deathmatch_')=>value})
    h.submit('Alice', {'kind'=>'command','action'=>action,field=>value}, context:context)
  end
  kill = ->(killer,victim) { send_action.call('dm_kill', "#{h.replay('Alice').state[:kill_sequence]+1}:#{killer}:#{victim}") }
  case mode
  when 'deathmatch'
    2.times { kill.call(1,2) }
    10.times { kill.call(0,1) }
    expected = {'alice'=>10,'bob'=>2,'carol'=>0}
  when 'team'
    2.times { kill.call(1,0) }
    3.times { kill.call(0,1) }
    2.times { kill.call(2,3) }
    expected = {'pair-a'=>5,'pair-b'=>2}
  when 'lms'
    5.times do |round|
      [1,2].each { |victim| 3.times { kill.call(0,victim) } }
      sequence = h.replay('Alice').state[:kill_sequence]
      send_action.call('dm_round_end', "#{round+1}:#{sequence}")
      send_action.call('dm_round_start', "#{round+2}:#{sequence}") if round < 4
    end
    expected = {'alice'=>5,'bob'=>0,'carol'=>0}
  when 'hill'
    [30,60,90,120].each { |score| send_action.call('dm_hill', game.hill_value(h.replay('Alice'), [score,10,3])) }
    expected = {'alice'=>120,'bob'=>10,'carol'=>3}
  end
  h.assert_converged(mode)
  result = read.call('Alice')
  users.each { |user| assert_equal(result,read.call(user)) }
  assert_equal(expected,result.fetch('summary').fetch('scores'), "Wrong native score for #{mode}")
  assert_equal('higher',result['summary']['score_order'])
  assert_equal([expected.keys.first],result['summary']['winners'])
  standings = GameRoomTournaments::StandingsRanking.calculate(units:expected.keys,
    results:[result['summary'].slice('participants','winners','scores','score_order').merge('id'=>'match-1')],
    points:GameRoomTournaments::Standings::MATCH_POINTS,criteria:GameRoomTournaments::StandingsRanking::CRITERIA)
  assert_equal(mode == 'team' ? [2,0] : mode == 'lms' ? [4,1,1] : [4,2,0], standings.map { |row| row['points'] })
  invalid = h.replay('Alice').dup
  invalid.winner = 'Bob'
  assert_raises(GameRoomGames::Base::Tournaments::InvalidResult) { game.tournament_result(invalid,options:options) }
end
puts 'PASS Deathmatch ordinary tournaments: all four native results, confirmed teams, standings, invalid outcome and immutable roster'
