# encoding: UTF-8
require_relative '../support/tournament_readiness_fixture'
require_relative '../support/tournament_coordination_port'
require_relative '../support/temporary_directory'

out=[]
GameRoomTest::TemporaryDirectory.create('local-busy-ready-') do |dir|
  f=TournamentReadinessFixture; p=f::Port.new; src=f::Context.new
  service=f.service(dir,p,src); own_id=nil; busy=nil
  p.hook=lambda do |event, arg|
    next unless event==:store_before
    own_id=arg.fetch('operation_id')
    busy=service.current(scope:f.scope,match_ref:f.match_ref)
  end
  outer=service.declare(request:f.request)
  after=service.current(scope:f.scope,match_ref:f.match_ref)
  raise unless outer[:state]==:confirmed && own_id && own_id==outer[:operation_id] && after[:state]==:confirmed && after[:operation_id].nil? &&
    busy[:state]==:blocked && busy[:reason]==:local_busy && !busy[:receipt] && p.calls.count(:store_before)==1
  out << {service:'readiness',conflicting_read_attributed_to_outer:busy[:operation_id]==own_id,retry_read_has_id:!after[:operation_id].nil?,writes:p.calls.count(:store_before)}
end
GameRoomTest::TemporaryDirectory.create('local-busy-coord-') do |dir|
  f=TournamentCoordinationFixture; request=f.request; p=TournamentCoordinationPort.new(request); ctx=f.context
  factory=lambda {GameRoomTournaments::CoordinationService.new(port:p,trusted_identity:'fixture:owner',directory:dir,registry:TournamentMatchFixture.registry,context:->{ctx})}
  service=factory.call; another=factory.call; own_id=nil; busy=nil; other=nil
  p.hook=lambda do |event,arg|
    next unless event==:reserve_before
    own_id=arg.fetch('operation_id')
    busy=service.reconcile(request:request)
    other=another.reconcile(request:request)
  end
  outer=service.request_match(request:request)
  raise [outer,busy,other].inspect unless outer[:state]==:bound && own_id && busy[:reason]==:local_busy && other[:reason]==:local_busy &&
    other[:operation_id].nil? && p.calls.count(:reserve_before)==1 && p.calls.count(:create_before)==1
  out << {service:'coordination',conflicting_read_attributed_to_outer:busy[:operation_id]==own_id,other_instance_busy_has_id:!other[:operation_id].nil?,reserve:p.calls.count(:reserve_before),bind:p.calls.count(:create_before)}
end
raise 'Busy read claimed the outer write receipt' if out.any? { |row| row[:conflicting_read_attributed_to_outer] }
puts 'PASS local busy reads never inherit another operation ID; the outer reservation and write run once'
