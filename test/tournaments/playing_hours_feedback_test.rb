require_relative '../support/settings_widget'
require_relative '../support/assertions'
require_relative '../../lib/tournaments/server_match_window'
include GameRoomTest::Assertions

app=EltenGameRoom.new; alerts=[]
app.define_singleton_method(:alert){|v|alerts<<v}
app.define_singleton_method(:run_network_task){|*a,**k,&work|work.call}
app.define_singleton_method(:missing_live_session_members){|_|[]}
game=GameRoomGames::TicTacToe.new
row={'__id'=>41,'owner'=>'Alice','__live_session_id'=>'local-room','tournament_match'=>{'leg'=>1},'game'=>game.id,'game_options'=>JSON.generate(game.default_options),'status'=>'waiting'}
room=LobbyRepository::TableSnapshot.new(table:row,members:%w[Alice Bob],bots:[],observers:[])
state=GameRoomLifecycle::State.new(room:room,game:game,game_snapshot:nil,replay:nil)
lobby=Object.new
lobby.define_singleton_method(:owner_of){|r|r.fetch('owner')}
lobby.define_singleton_method(:snapshot_for){|*,**|room}
lobby.define_singleton_method(:playing?){|_|false}
app.instance_variable_set(:@lobby,lobby)
repository=Object.new
repository.define_singleton_method(:session_id){|session|session ? session.fetch('__id') : 0}
repository.define_singleton_method(:start_session){|**|raise 'Match started outside the allowed window'}
app.instance_variable_set(:@games,repository)
start=Time.utc(2026,11,30,12).to_i
c={'starts_at'=>start,'windows'=>[],'daily_hours'=>{'start'=>'12:00','end'=>'12:02','utc_offset_minutes'=>0}}
now=start+120
deadline=nil
guard=-> { GameRoomTournaments::ServerMatchWindow.current(c,now,deadline_at:deadline) }
svc=Object.new
svc.define_singleton_method(:open_match){|**|guard.call}
svc.define_singleton_method(:start_parameters){|*,**|guard.call}
app.define_singleton_method(:ordinary_tournament_service){|_|svc}
app.instance_variable_set(:@ordinary_tournament_services,{one:svc})
assert_equal('Integer',GameRoomTournaments::ServerMatchWindow.current(c,start+119)['closes'].class.name)
[:open,:start].product([:hours,:deadline,:before_start]).each do |method, boundary|
  alerts.clear
  now = boundary == :before_start ? start-1 : start+120
  deadline = boundary == :deadline ? now : nil
  if method == :open
    app.send(:open_ordinary_tournament_match,{}, {'match_id'=>'a'*64,'leg'=>1})
  else
    app.send(:start_new_game,row,state:state)
  end
  assert_equal(1,alerts.length)
  expected = {hours:/playing hours/i,deadline:/deadline/i,before_start:/not started/i}.fetch(boundary)
  assert(alerts.first.match?(expected), "Wrong feedback for #{method}/#{boundary}: #{alerts.inspect}")
end
puts 'PASS both match entry and start distinguish playing hours, final deadline and future start'
