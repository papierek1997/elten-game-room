# frozen_string_literal: true
module GameRoomPowerEmpires
  # A spectator has no army, private economy or command sequence. The same
  # bounded sector decoder serves local and remote read-only observations.
  module RemoteObservation
    attr_reader :spectator_perspective,:spectator_seats
    def spectating?; @spectating==true; end
    def set_spectator_perspective(value)
      return false unless spectating? && (value.nil? || value.is_a?(Integer) && value.between?(0,@spectator_seats-1))
      @spectator_perspective=value
      @observation_generation=(@observation_generation || 0)+1
      clear_observation
      true
    end
    def present_observation_audio(mix,listener:,audible:true)
      audio=@observation_audio
      @observation_audio=nil
      return [] unless audio && @clock.call-audio[2]<=1.0
      mix.render(audio[1],tick:audio[0],listener:listener,audible:audible)
    end

    private
    def clear_observation
      @navigation_memory={}
      @seen=@entry=@ambient=nil
      @observation_audio=nil
      @sector_page=0
      @sector_rows={}
      @next[:watch]=0.0
      @revision+=1
    end
    def observation_hello(data)
      size=data['size']
      count=data['seats']
      tick=data['tick']
      valid=data['watch']==true && tick.is_a?(Integer) && tick>=0 && size.is_a?(Array) && size.size==2 &&
        size.all? { |n| n.is_a?(Integer) && n.between?(1,64) } &&
        count.is_a?(Integer) && count.between?(1,GameRoomTableControl::MAX_SEATS)
      @spectating=valid
      unless valid
        @summary=nil
        @spectator_perspective=@spectator_seats=nil
        clear_observation
        return
      end
      @width,@height=*size
      @spectator_seats=count
      @spectator_perspective=nil if @spectator_perspective && @spectator_perspective>=count
      @tree=TechTree.for_layer(data['rules'])
      @original=data['original']==true
      metres=data['metres']
      @sector_metres=metres.is_a?(Numeric) && metres.between?(1,1000) ? metres : 12
      @summary={tick:tick,outcome:@public_result}
      @roster=[]
      @first_scan=@complete_scan=true
      @sector ||= 0
      receive_participant_fates(data['fates'])
    end
    def receive_participant_fates(rows)
      @participant_fates=Array(rows).first(GameRoomTableControl::MAX_SEATS).map { |f| %w[surrender eliminated].include?(f) ? f.to_sym : nil }
    end
    def apply_observation(arg,data)
      return unless spectating? && arg[0]==@spectator_perspective && arg[1]==@observation_generation && data.is_a?(Hash) &&
        data['generation']==@observation_generation &&
        data.key?('perspective') && data['perspective']==@spectator_perspective &&
        data['tick'].is_a?(Integer) && data['tick']>=@summary[:tick]
      @summary={tick:data['tick'],outcome:data['result']=='draw' ? :draw : data['result']}
      receive_participant_fates(data['fates'])
      receive_observation_audio(data,@watch_sent) if arg[2]==@sector
      apply_sector_page(arg.drop(2),data)
      @next[:watch]=0.0 if @sector_page>0
    end
    def receive_observation_audio(data,sent)
      if data['tick'].is_a?(Integer) && data['fx'].is_a?(Array)
        fx=data['fx'].first(Cues::FRAME_LIMIT).filter_map do |r|
          next unless r.is_a?(Array) && r.size==3 && r[0].is_a?(Integer) && r[0].between?(0,@width*@height-1) &&
            r[1].is_a?(String) && Cues::EVENTS.key?(r[1].to_sym) && r[2].is_a?(Integer) && r[2].between?(0,10200)
          [r[0],r[1].to_sym,r[2]]
        end
        # A late reliable reply must not replay old combat after the UI returns.
        @observation_audio=[data['tick'],fx,@clock.call] if sent && @clock.call-sent<=1.0
      end
    end
  end

  # The host may itself be an observer after a handoff. Keep its rendering on
  # the same query/decoder path without borrowing or draining a player's seat.
  class LocalObservation
    attr_reader :epoch
    def initialize(authority,viewer)
      @authority,@viewer=authority,viewer
      @epoch=Object.new
      @responses={}
      @next=0
    end
    def ready; true; end
    def tick; end
    def request(type,arg=nil)
      return unless %w[hello watch].include?(type) && @responses.size<4
      @next+=1
      @responses[@next]=JSON.parse(JSON.generate(@authority.query(@viewer,type,arg)))
      @next
    end
    def answered?(id); @responses.key?(id); end
    def pending?(_id); false; end
    def take(id); @responses.delete(id); end
    def present_audio(_mix,listener:,audible:); end
    def close; @responses.clear; end
  end
end
