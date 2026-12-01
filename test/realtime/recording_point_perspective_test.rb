require_relative '../support/recordings'
require_relative '../../lib/recordings/information'
include RecordingTest

# These are native presentation names, not an encoded delimited roster. A
# replacement in the same millisecond after a goal cannot change who scored.
[%w[Alice Bob], ['Anna; X','Bob: 2','Chris','Daria']].each do |names|
  four=names.size==4
  teams=four ? [1,1,0,0] : [0,1]
  doc=RecordingTest.document
  doc['metadata']['players']=names
  doc['metadata']['options']['team_seats']=teams
  frame=doc['timeline'].first['data']
  frame['players']=names;frame['teams']=teams
  frame['snapshot'].merge!('teams'=>teams,'receiver'=>2,'p'=>[25]*4,'shields'=>[0]*4,'edges'=>[0]*4) if four
  point=doc['timeline'][2]
  point['data']['args']=[[22,21]]
  point['data']['kwargs']['score_text']='original perspective'
  # Main case uses the prior frame. The pre-frame case must use the recorded
  # metadata, not preview a frame in the future or assume alternating seats.
  [false,true].each do |pre_frame|
    swapped=frame.merge('players'=>names.map{|p|"New #{p}"},'scores'=>[22,21])
    doc['timeline']=(pre_frame ? [] : [{'t'=>0,'kind'=>'frame','data'=>frame}])+
      [point,{'t'=>point['t'],'kind'=>'frame','data'=>swapped}]
    names.each_index do |seat|
      wall=0.0;events=[]
      player=GameRoomRecordings::Player.new(doc,clock:->{wall},renderer:->(clock) {
        audio=RecordingTest::Audio.new(events,clock)
        audio.define_singleton_method(:recording_seek){|_|}
        audio
      })
      player.seat=seat;player.play;wall=1.5;player.tick
      ordered=if four
        teams[seat]==1 ? 'Team B: Anna; X and Bob: 2: 21; Team A: Chris and Daria: 22.' :
          'Team A: Chris and Daria: 22; Team B: Anna; X and Bob: 2: 21.'
      else
        seat==1 ? 'Bob: 21; Alice: 22.' : 'Alice: 22; Bob: 21.'
      end
      player.seek(1600)
      actual=events.select{|e|e.first==:point}.map{|e|[e[3][:viewer],e[3][:score_text]]}
      assert(actual==[[teams[seat],ordered]]*2,"Wrong point perspective: #{actual.inspect}")
      assert(player.players==swapped['players'],'The current screen lost the new roster')
      player.close
    end
  end
end
puts 'PASS spoken Pong score follows the selected seat, historical lineup and side on playback and seek'
