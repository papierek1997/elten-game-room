require_relative '../../support/session_runner'
require_relative '../../support/tournament_public_service'
require_relative '../../support/tournament_server_plan_table'
require_relative '../../support/tournament_presence_native'
require_relative '../../support/deathmatch/tournament_program'
require_relative '../../../lib/tournaments/public_service'
require_relative '../../../lib/tournaments/ordinary_match_service'
include TournamentPublicServiceSupport

%w[deathmatch team lms hill].each do |mode|
  sandbox do |ctx|
    game = GameRoomGames::Deathmatch.new
    users = mode == 'team' ? %w[Alice Bob Carol Dave] : %w[Alice Bob]
    options = game.new_game_options('mode'=>mode,'map'=>'arena','round_limit'=>5,'team_frag_limit'=>5)
    values = draft('deathmatch').merge('game_options'=>options,'players_per_match'=>users.size,
      'windows'=>[],'starts_at'=>210,'deadline_at'=>0)
    ctx.actor = 'Alice'
    publisher = ctx.service(journal:ctx.reopen_journal)
    published = publisher.publish(**params('deathmatch',draft:values))
    assert_equal('confirmed',published['status'])
    row = ctx.gateway.read_rows('tournament_announcements').last
    reference = {'author'=>'alice','publication_key'=>row.fetch('publication_key')}
    users.each do |user|
      ctx.actor = user
      joined = ctx.service(journal:ctx.reopen_journal).join(tournament_id:row['__id'])
      assert_equal('confirmed',joined['status'])
    end
    ctx.actor = 'Alice'
    if mode == 'team'
      [%w[alice bob],%w[bob alice],%w[carol dave],%w[dave carol]].each do |pair|
        ctx.actor = pair.first.capitalize
        participant_service = ctx.service(journal: ctx.reopen_journal)
        assert_equal('confirmed',participant_service.set_partner(tournament_id:row['__id'],account:pair.first,
          partner:pair.last,intent_id:'pair-'+pair.first)['status'])
      end
    end
    ctx.actor = 'Alice'
    ctx.now = 210
    source = publisher.server_schedule_source(publication_ref:reference)
    candidate = source.fetch('candidate')
    match = candidate.fetch('matches').first
    assert_equal(1,candidate['matches'].size)
    h = NativeRoomHarness.new(game:game,users:users,options:options)
    programs = users.to_h { |user| [user,DeathmatchTournamentProgram.new(h.broker.endpoint(user))] }
    lobbies = users.to_h { |user| [user,LobbyRepository.new(programs[user],transport:h.transports[user],server_tables:Object.new)] }
    h.as('Alice') { lobbies['Alice'].close_table(h.table) }
    docs = TournamentServerPlanTableSupport::Table.new(user:-> {ctx.actor})
    journals = users.to_h { |user| [user,T::OperationJournal.new(directory:File.join(ctx.directory,'match',user),owner:user.downcase,backend_identity:'native-dm')] }
    services = users.to_h do |user|
      [user,T::OrdinaryMatchService.new(program:programs[user],registry:GameRoomGames::CATALOG,lobby:lobbies[user],games:h.repositories[user],
        transport:h.transports[user],table:docs.for_user(user),journal:journals[user],source:-> {source},user:-> {user})]
    end
    runner = nil
    begin
      table = h.as('Alice') { services['Alice'].open_match(match_id:match['match_id'],leg:match['leg']) }
      h.instance_variable_set(:@table,table)
      users.drop(1).each { |user| h.as(user) { services[user].open_match(match_id:match['match_id'],leg:match['leg']) } }
      native = game.new_game_options(JSON.parse(table['game_options']))
      parameters = services['Alice'].start_parameters(table,players:users.reverse,options:native)
      session = h.as('Alice') { h.repositories['Alice'].start_session(table:table,game:game.id,players:users,options:JSON.generate(native),**parameters) }
      h.instance_variable_set(:@session,session)
      assert_equal(table['tournament_match'],session['__tournament_match'])
      completion_calls = 0
      runner = h.as('Alice') do
        GameRoomSessionRunner.new(program:programs['Alice'],transport:h.transports['Alice'],repository:h.repositories['Alice'],game:game,
          session:session,table:table,owner:'Alice',viewer:'Alice',context:GameRoomGames::ActionContext.new,
          room_snapshot_provider:-> {lobbies['Alice'].snapshot_for(table)},covered:-> {true},
          completion_observer:->(current,replay,events) { completion_calls += 1; services['Alice'].observe(table,current,replay,events) })
      end
      send_action = ->(action,value) do
        field = action == 'dm_kill' ? 'kill' : action == 'dm_hill' ? 'hill' : 'round'
        h.submit('Alice',{'kind'=>'command','action'=>action,field=>value},
          context:GameRoomGames::ActionContext.new(table_owner:'Alice',local_data:{action.sub('dm_','deathmatch_')=>value}))
        step(h,runner,'Alice')
      end
      users.each_index do |seat|
        value = game.profession_value(h.replay('Alice'), seat, 'soldier')
        h.submit('Alice', {'kind'=>'command','action'=>'dm_profession','profession'=>value},
          context:GameRoomGames::ActionContext.new(table_owner:'Alice',local_data:{'deathmatch_profession'=>value}))
        step(h,runner,'Alice')
      end
      assert_equal(Array.new(users.size, 'soldier'), h.replay('Alice').state[:professions])
      kill = -> { send_action.call('dm_kill',"#{h.replay('Alice').state[:kill_sequence]+1}:0:1") }
      case mode
      when 'deathmatch' then 10.times { kill.call }
      when 'team' then 5.times { kill.call }
      when 'lms'
        5.times do |round|
          3.times { kill.call }
          sequence = h.replay('Alice').state[:kill_sequence]
          send_action.call('dm_round_end',"#{round+1}:#{sequence}")
          send_action.call('dm_round_start',"#{round+2}:#{sequence}") if round < 4
        end
      when 'hill'
        [30,60,90,120].each { |score| send_action.call('dm_hill',game.hill_value(h.replay('Alice'),[score,0])) }
      end
      assert(h.replay('Alice').finished? && completion_calls > 0, 'Normal runner did not report completion')
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC)+5
      loop do
        error = services['Alice'].take_error
        raise error if error
        view = services['Bob'].result_view
        break if view['results'].size == 1
        raise 'No tournament receipt' if Process.clock_gettime(Process::CLOCK_MONOTONIC)>deadline
        Thread.pass
      end
      view = services['Bob'].result_view
      assert_equal([2,0],view['standings'].map { |unit| unit['points'] })
      assert_equal(2,view['results'].first['summary']['participants'].size)
      before = docs.insert_count
      snapshot = h.repositories['Alice'].snapshot_for(session)
      3.times { services['Alice'].observe(table,snapshot.session,h.replay('Alice'),snapshot.events) }
      assert_equal(view,services['Alice'].result_view)
      assert_equal(before,docs.insert_count,'Repeated completed replay published another result')
      blocked = assert_raises(T::OrdinaryMatchService::Blocked) { services['Bob'].open_match(match_id:match['match_id'],leg:match['leg']) }
      assert_equal(:result_already_recorded,blocked.code)
    ensure
      runner&.close
      services.each_value(&:close)
    end
  end
end
puts 'PASS four Deathmatch modes: public publication/registration/teams/plan, native table/start, runner completion, single receipt and shared standings'

game = GameRoomGames::Deathmatch.new
TournamentForfeitNative.with_fixture(game: game, options: game.new_game_options(game.default_options),
    program_class: DeathmatchTournamentProgram) do |fixture|
  fixture.start
  h, clock = fixture.h, [0.0]
  runner = TournamentPresenceNative.runner(fixture, 'Alice', clock)
  step(h, runner)
  h.as('Bob') { h.view('Bob').leave }
  step(h, runner)
  assert_equal(['Bob'], TournamentPresenceNative.presence(h).fetch('absent'))
  assert(TournamentPresenceNative.snapshot(h).session['__frozen'], 'Absence did not pause the realtime tournament')
  clock[0] += 15
  step(h, runner)
  assert(h.join('Bob'))
  step(h, runner)
  assert(!TournamentPresenceNative.snapshot(h).session['__frozen'], 'The returning Deathmatch player did not resume the match')
  h.as('Bob') { h.view('Bob').leave }
  step(h, runner)
  18.times { clock[0] += 15; step(h, runner) }
  assert(!GameRoomTournamentPresence.ended?(TournamentPresenceNative.snapshot(h).session), 'Forfeit before five minutes')
  clock[0] += 15
  step(h, runner)
  snapshot = TournamentPresenceNative.snapshot(h)
  assert(GameRoomTournamentPresence.ended?(snapshot.session), 'The shared absence limit did not end the Deathmatch duel')
  assert_equal('Bob', snapshot.session.dig('__tournament_presence', 'loser'))
  binding = fixture.services.fetch('Alice').instance_variable_get(:@bindings).fetch(h.table['__id']).first
  result = GameRoomTournaments::OrdinaryMatchResults.capture(registry: GameRoomGames::CATALOG,
    binding: binding, session: snapshot.session, replay: h.replay('Alice'), events: snapshot.events)
  assert_equal(['alice'], result.fetch('summary').fetch('winners'))
ensure
  runner&.close
end
puts 'PASS Deathmatch duel: shared absence timer, player return and automatic forfeit'
