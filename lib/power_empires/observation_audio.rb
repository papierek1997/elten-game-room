# frozen_string_literal: true
module GameRoomPowerEmpires
  # Independent, bounded presentation buffers. Watching never drains a player's
  # effects or changes that player's listener. No buffer is in a saved journal.
  module ObservationAudio
    OBSERVER_LIMIT=64
    def observe_audio(name,perspective,generation,sector)
      @observation_frames ||= {}
      @observation_frames.delete_if { |_,r| @tick-r[2]>50 }
      key=name.to_s.downcase
      row=@observation_frames[key]
      signature=[perspective,generation]
      unless row && row[0]==signature
        return [] if !row && @observation_frames.size>=OBSERVER_LIMIT
        row=@observation_frames[key]=[signature,Cues::Frame.new,@tick]
      end
      row[2]=@tick
      row[1].listen(sector,map.width)
      row[1].drain(@tick) { |s,c| perspective.nil? || c==:own_loss || visible?(perspective,s) }
    end

    private
    def observation_effect(perspective,pair)
      return unless @observation_frames
      @observation_frames.each_value do |(signature,frame,last)|
        frame.add(pair,@tick) if signature[0]==perspective && @tick-last<=50
      end
    end
  end
end
