require_relative '../support/duck_challenge_native'
require_relative '../../games/three_five_eight'
class ExchangeCountRepository
 def players_for(_); %w[A B C]; end
 def actor_of(e,_=nil); e.fetch('actor'); end
 def event_id(e); e.fetch('id'); end
end
GameRoomLocalization.boot(settings:{'interface_language'=>'en'},host_language:'en')
game=GameRoomGames::ThreeFiveEight.new
repo=ExchangeCountRepository.new
session={'options'=>JSON.generate(game.normalize_options('variant'=>'mizerka'))}
[[0,0,0],[13]].each do |counts|
 events=[{'id'=>1,'actor'=>'A','action'=>'deal','value'=>"1|0|#{'0'*32}"},{'id'=>2,'actor'=>'B','action'=>'choose_contract','value'=>'H'}]
 replay=game.replay(session,events,repo)
 counts.each do |count|
  replay=game.replay(session,events,repo)
  actor=replay.current_player
  count.times do
   replay=game.replay(session,events,repo)
   events << {'id'=>events.size+1,'actor'=>actor,'action'=>'discard','value'=>replay.state[:hands][actor].first}
  end
  events << {'id'=>events.size+1,'actor'=>actor,'action'=>'quota_draw','value'=>''}
  replay=game.replay(session,events,repo)
  assert(replay.state[:quota_previous_exchange]==[actor,count],'zero/full draw result missing')
  assert(game.describe_event(events.last,repo,replay,actor).first=="#{actor} exchanged #{count} cards.",'zero/full draw speech incorrect')
 end
 assert(replay.state[:phase]==:playing,'zero/full draw did not start play')
end
puts 'PASS Mizerka zero exchanges and full talon exhaustion announcements'
