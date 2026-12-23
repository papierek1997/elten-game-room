# frozen_string_literal: true
require_relative 'match'
require_relative 'audio_link'
require_relative '../realtime/event_channel'
require 'base64'

module GameRoomPowerEmpires
  # A private, addressed conversation between every seat and the host.
  # Wire sequences are per destination: another player's private reply
  # must not look like a sequence gap to somebody who never received it.
  class Radio
    DIALECT = 'pg-power-empires-private-18'
    MAX_PENDING = 32
    # A crowded sector or eight active factories can exceed the single-event
    # budget. Small replies still use one message; orders are never split or
    # replayed here. Parts belong to a pending, privately addressed reply.
    PART_CHARS = 600
    MAX_PARTS = 48
    REQUESTS = %w[hello sector landmark units factory technology alerts order watch ally_units ally_factory ally_technology].freeze
    REPLY_TIMEOUT = GameRoomRealtime::Operation::TIMEOUT * 3
    attr_reader :ready,:responses,:epoch
    def initialize(channel,match_key:,owner:,viewer:,authority:nil,clock:-> {Process.clock_gettime(Process::CLOCK_MONOTONIC)})
      @channel,@match,@owner,@viewer,@authority,@clock = channel,match_key,owner,viewer,authority,clock
      raise ArgumentError,'wrong authority' if (!!authority) != viewer.casecmp?(owner)
      @channel.enable_events(DIALECT,membership_sequences:true)
      # Correlation only, never authentication. The native endpoint and
      # confirmed seat identify the player. Old replies from the same account
      # cannot satisfy a new client's coincidentally numbered first request.
      @client_nonce=Random.urandom(8).unpack1('H*')
      @audio=AudioLink.new(@channel,@match,@clock)
      @out,@pending,@responses,@req = {},{},{},0
      @parts={}
      @ready=false
    end

    def request(type,arg=nil)
      return if @authority || !@ready || @pending.size>=MAX_PENDING
      return unless REQUESTS.include?(type)
      number=@req+1
      return unless send_to(@owner,{'request'=>number,'client'=>@client_nonce,'op'=>type,'arg'=>arg})
      @req=number
      @pending[number]=[type,@clock.call]
      number
    end

    def take(number)
      @responses.delete(number)
    end

    def pending?(number); @pending.key?(number); end
    def answered?(number); @responses.key?(number); end
    def present_audio(mix,listener:,audible:true); @audio.present(mix,listener:listener,audible:audible); end

    def tick
      @channel.tick
      epoch=@channel.epoch
      if @epoch!=epoch
        @epoch=epoch
        @out.clear
        @pending.clear
        @parts.clear
        @responses.clear
        @audio.reset
      end
      @ready = @channel.connected? && !epoch.nil?
      return unless @ready
      @channel.take_events.each do |sender,packet|
        body=packet['d']
        n=body['request']
        next unless n.is_a?(Integer) && n.between?(1,GameRoomRealtime::Protocol::MAX_SEQUENCE)
        client=body['client']
        next unless client.is_a?(String) && client.bytesize==16 && /\A[0-9a-f]{16}\z/.match?(client)
        if @authority
          op=body['op']
          next unless REQUESTS.include?(op)
          data=if op=='order'
            @authority.respond_to?(:order_receipt) ? @authority.order_receipt(sender,body['arg']) : @authority.receive(sender,body['arg'])
          else @authority.query(sender,op,body['arg']) end
          @audio.subscribe(sender,client,@authority) if op=='hello' && data&.key?('seat')
          send_to(sender,{'request'=>n,'client'=>client,'reply'=>op,'data'=>data})
        else
          next unless sender.casecmp?(@owner) && client==@client_nonce
          pending=@pending[n]
          next unless pending && pending.first==body['reply']
          if body.key?('part')
            completed=receive_part(n,body['part'])
            next unless completed
            data=completed[0]
          else
            next unless body.key?('data')
            data=body['data']
          end
          @pending.delete(n)
          @parts.delete(n)
          @responses.shift if @responses.size>=MAX_PENDING
          @responses[n]=data
        end
      end
      packets=@channel.take_packets
      if @authority
        @audio.broadcast(@authority,@epoch)
      else
        @audio.receive(packets[@owner.downcase],@client_nonce)
      end
      # A complete reply may already have arrived while ELTEN was covered.
      # Drain it before expiry. Never turn an expired order into a fresh one;
      # the seat's receipt/sequence is available on the next baseline.
      now=@clock.call
      @pending.delete_if { |_n,(_op,time)| now-time>REPLY_TIMEOUT }
      @parts.keep_if { |n,_| @pending.key?(n) } unless @parts.empty?
    end

    def close
      @ready=false
      @channel.close
      @audio.reset
      @responses.clear
      @pending.clear
      @parts.clear
    end

    private
    def receive_part(n,part)
      return unless part.is_a?(Array) && part.size==3
      i,total,chars=part
      return unless total.is_a?(Integer) && total.between?(2,MAX_PARTS) &&
        i.is_a?(Integer) && i.between?(0,total-1) && chars.is_a?(String) &&
        chars.bytesize.between?(1,PART_CHARS) && (i==total-1 || chars.bytesize==PART_CHARS)
      chunks=@parts[n] ||= Array.new(total)
      return unless chunks.size==total
      chunks[i] ||= chars
      return if chunks.include?(nil)
      [JSON.parse(Base64.strict_decode64(chunks.join),max_nesting:12,create_additions:false)]
    rescue ArgumentError,JSON::ParserError
      @parts.delete(n)
      nil
    end
    def send_to(name,payload)
      key=name.downcase
      n=@out.fetch(key,0)+1
      packet=begin
        GameRoomRealtime::Protocol.encode(match:@match,epoch:@epoch,sequence:n,kind:'event',body:payload)
      rescue ArgumentError
        return false unless @authority && payload.key?('reply') && payload.key?('data')
        data=Base64.strict_encode64(JSON.generate(payload['data']))
        return false unless data.bytesize.between?(PART_CHARS+1,MAX_PARTS*PART_CHARS)
        total=(data.bytesize+PART_CHARS-1)/PART_CHARS
        header=payload.reject { |k,_| k=='data' }
        return total.times.all? { |i| send_to(name,header.merge('part'=>[i,total,data.byteslice(i*PART_CHARS,PART_CHARS)])) }
      end
      return false unless @channel.send_event(packet,only:name)
      @out[key]=n
      true
    end
  end
end
