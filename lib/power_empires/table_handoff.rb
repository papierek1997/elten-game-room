# frozen_string_literal: true
require_relative 'hosted_match'
require_relative '../realtime/event_channel'

module GameRoomPowerEmpires
  # A private channel for exactly the two referees. Its identity is derived
  # from the durable predecessor generation and the confirmed successor. Do
  # not multiplex old-world orders or send the journal to a spectator.
  class TableHandoff
    WINDOW = 8
    IDLE_TIMEOUT = 45
    RETRY = 0.8
    attr_reader :authority, :digest, :failed, :acknowledged
    def idle_since; @activity; end
    # The successor's progress in replaying the battle, once it has the journal.
    def restore_percent; @authority.restore_percent if @receiving && @authority && !@digest; end

    def self.key(match, previous, owner)
      Digest::SHA256.hexdigest([match, 'handoff', previous, owner.downcase].join(':'))[0,24]
    end

    def initialize(channel:,key:,previous:,owner:,viewer:,source:,config:,clock:)
      @channel,@key,@previous,@owner,@viewer,@config,@clock=channel,key,previous,owner,viewer,config,clock
      @receiving=viewer.casecmp?(owner)
      raise ArgumentError,'not a referee' unless @receiving || viewer.casecmp?(previous)
      @peer=@receiving ? previous : owner
      @activity=clock.call
      @next_request=@next_index=@out=0
      channel.enable_events('pg-power-empires-handoff-5',membership_sequences:true)
      if @receiving
        @receiver=HostedMatch::Receiver.new(old_owner:previous,viewer:viewer)
      elsif source
        @source=source
        source.hold_for(owner,confirmed_owner:owner)
        @transfer=source.transfer(recipient:owner,confirmed_owner:owner)
      end
    rescue HostedMatch::Invalid
      @failed=true
    end

    def frame
      return if @closed || @failed
      @channel.tick
      now=@clock.call
      if @channel.epoch && @epoch!=@channel.epoch
        @epoch=@channel.epoch
        @out=@next_request=0
      end
      if @receiving && @authority
        unless @digest
          # A large army must not block the UI while the referee catches up.
          # The injected clock keeps this budget deterministic in tests.
          # No battle runs here meanwhile, so most of a frame may be used.
          cutoff=now+0.012
          96.times do
            if @authority.restore_step(budget:1)
              @digest=@receiver.digest
              @next_request=0
              @receipt_until=now+IDLE_TIMEOUT
              break
            end
            break if @clock.call>=cutoff
          end
        end
        # A leaving referee may be waiting in a modal, without stack
        # refreshes. Repeat only the receipt until public commit closes
        # this endpoint, never the restore itself.
        if @digest && now>=@next_request && now<@receipt_until && @channel.connected? && @channel.epoch
          send_to_peer({'received'=>@digest})
          @next_request=now+RETRY
        end
        return
      end
      unless @channel.connected? && @channel.epoch
        @failed=true if @receiving && now-@activity>=IDLE_TIMEOUT
        return
      end
      @channel.take_events.each do |sender,packet|
        next unless @peer.casecmp?(sender)
        body=packet['d']
        if @receiving && body.key?('part') && !@authority
          state=@receiver.accept(sender:sender,confirmed_owner:@owner,packet:body['part'])
          next unless [:more,:complete].include?(state)
          @next_index+=1
          @activity=now
          @next_request=0 if (@next_index % WINDOW).zero?
          if state==:complete
            @authority=@receiver.recover(confirmed_owner:@owner,**@config)
          end
        elsif !@receiving && @transfer && body['received']==@transfer.digest
          # The peer holds a complete image. Keep ours until its receipt is
          # public: ownership may still move on before that.
          @acknowledged=true
        elsif !@receiving && @transfer && (i=body['want']).is_a?(Integer) && i.between?(0,@transfer.parts-1)
          # Only the newest cursor matters. One bounded window per frame.
          if !@furthest || i>@furthest
            @furthest=i
            @activity=now
          end
          @wanted=i
        end
      end
      # Check the queued reply before timing out after a covered frame.
      if @receiving && !@authority && now-@activity>=IDLE_TIMEOUT
        @failed=true
      elsif @receiving && !@authority && now>=@next_request
        send_to_peer({'want'=>@next_index})
        @next_request=now+RETRY
      elsif @wanted
        start,@wanted=@wanted,nil
        (start...[start+WINDOW,@transfer.parts].min).each do |i|
          break unless send_to_peer({'part'=>@transfer.part(i)})
        end
      end
    rescue HostedMatch::Invalid
      @failed=true
    end

    def committed(owner,digest)
      # The receiver's public, authenticated receipt is the acknowledgement;
      # a lost final private packet cannot strand a restored battle.
      if !@committed && @transfer && @transfer.digest[0,32]==digest && @owner.casecmp?(owner)
        @source.acknowledge(sender:owner,digest:@transfer.digest,confirmed_owner:@owner)
        @acknowledged=@committed=true
      end
    end

    def close
      return if @closed
      @closed=true
      @channel.close
    end

    private
    def send_to_peer(payload)
      n=@out+1
      msg=GameRoomRealtime::Protocol.encode(match:@key,epoch:@epoch,sequence:n,kind:'event',body:payload)
      return false unless @channel.send_event(msg,only:@peer)
      @out=n
      true
    end
  end
end
