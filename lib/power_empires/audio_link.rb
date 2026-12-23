# frozen_string_literal: true
require_relative 'cues'
require_relative '../realtime/protocol'

module GameRoomPowerEmpires
  # Replaceable, per-listener audio frames, never a durable record. Locations
  # come from World#take_activity after its visibility check, not from a
  # common world feed. Numeric cue tokens keep even a full frame in one UDP
  # packet; the audio dialect owns this stable order.
  class AudioLink
    # New cues go at the end so neither the original sorted tokens
    # (including the retired click) nor the allied voice tokens move.
    ALLY_COUNTS=Cues::COUNT_KEYS.fetch(:ally)
    APPENDED=(ALLY_COUNTS+[:transport_flight,:offensive_signal]).freeze
    EVENTS=((Cues::EVENTS.keys+[:production]-APPENDED).sort+APPENDED).freeze
    CODE=EVENTS.each_with_index.to_h.freeze
    LIMIT=Cues::FRAME_LIMIT
    def initialize(channel,match,clock)
      @channel,@match,@clock=channel,match,clock
      reset
    end
    def reset
      @listeners={}
      @latest=@received=@previous=nil
    end
    def subscribe(name,client,authority)
      return if @listeners.dig(name,0)==client
      return unless authority.sound_frame(name) # no seat for a spectator; discard old effects on return
      @listeners[name]=[client,authority.world.tick]
    end
    def broadcast(authority,epoch)
      tick=authority.world.tick
      @listeners.delete_if do |name,info|
        next false if info[1]==tick
        info[1]=tick
        pairs=authority.sound_frame(name)
        next true unless pairs
        fx=pairs.first(LIMIT).filter_map { |s,cue,point| k=CODE[cue]; [s,k,point] if k }
        next false if fx.empty?
        packet=GameRoomRealtime::Protocol.encode(match:@match,epoch:epoch,sequence:tick+1,kind:'state',
          body:{'client'=>info[0],'tick'=>tick,'fx'=>fx})
        # A lost/unsent effect stays lost. A temporary failure must not mute
        # that seated player for the rest of the match.
        @channel.send(packet,only:name)
        false
      end
    end
    def receive(packet,client)
      now=@clock.call
      skip=@previous && now-@previous>1.0
      @previous=now
      @latest=nil
      return if !packet || skip || packet['k']!='state'
      body=packet['d']
      return unless body.is_a?(Hash) && body['client']==client && (n=body['tick']).is_a?(Integer) &&
        n>=0 && (!@received || n>@received) && packet['n']==n+1 &&
        (fx=body['fx']).is_a?(Array) && fx.size.between?(1,LIMIT)
      return unless fx.all? { |row| row.is_a?(Array) && row.size==3 && row[0].is_a?(Integer) &&
        row[0].between?(0,4095) && row[1].is_a?(Integer) && row[1].between?(0,EVENTS.size-1) &&
        row[2].is_a?(Integer) && row[2].between?(0,10200) }
      @received=n
      @latest=[n,fx.map { |s,k,p| [s,EVENTS[k],p] }]
    end
    def present(mix,listener:,audible:true)
      tick,fx=@latest
      @latest=nil
      fx ? mix.render(fx,tick:tick,listener:listener,audible:audible) : []
    end
  end
end
