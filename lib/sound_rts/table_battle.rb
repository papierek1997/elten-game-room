# frozen_string_literal: true
require_relative 'battle'
require_relative 'guest_battle'
require_relative 'hosted_match'
require_relative 'soundscape'

module GameRoomRTS
  # Boundary between an already-confirmed Power Games table and its battle.
  # It never owns table discovery, invitations or result storage. A receiving
  # account may present the outcome but cannot commit a second result.
  class TableBattle
    attr_reader :field,:authority,:radio,:guest
    def initialize(program:,match_key:,owner:,viewer:,accounts:,layout:,seed:,members:,make_field:,
      on_field:,on_result:,publish_result:,on_spectator: -> {},teams:nil,bots:{},bank:nil,authority:nil,
      clock: -> {Process.clock_gettime(Process::CLOCK_MONOTONIC)},channel:nil,speed:1)
      @program,@match,@viewer,@clock,@bank=program,match_key,viewer,clock,bank
      @host=viewer.casecmp?(owner)
      names=accounts.map(&:downcase)
      raise ArgumentError,'bots outside confirmed seats' unless bots.all? { |s,d| s.is_a?(Integer) &&
        s.between?(0,names.size-1) && Commander::INTERVAL.key?(d) }
      raise ArgumentError,'a non-owner cannot run the world' if !@host && authority
      @authority=@host ? (authority || HostedMatch.new(match_id:match_key,layout:layout,seed:seed,
        accounts:accounts,owner:owner,teams:teams,bots:bots)) : nil
      @radio=Radio.new(channel || GameRoomRealtime::EventChannel.new(program:program,match:match_key,
        owner:owner,viewer:viewer,clock:clock,members:members),match_key:match_key,owner:owner,viewer:viewer,
        authority:@authority,clock:clock)
      @mix_for=->(width){ @bank && Soundscape.new(@bank,width) }
      finish=->(side) do
        next if @finished
        @finished=true
        publish_result.call(side) if @host
        on_result.call(side)
      end
      if @host
        number=names.index(viewer.downcase)
        raise ArgumentError,'a computer cannot host this skirmish' if number && bots.key?(number)
        @battle=Battle.new(@authority.world,clock:clock,advance:@authority.method(:step),finished:finish,speed:speed)
        mix=@mix_for.call(@authority.world.map.width)
        if number
          @field=make_field.call(@authority.seat(number),mix)
          @battle.listen(number,field:@field,mix:mix)
          on_field.call(@field)
        else
          on_spectator.call
        end
      else
        @guest=GuestBattle.new(@radio,clock:clock,mix:@mix_for,make_field:make_field,speed:speed,
          ready:->(f){@field=f;on_field.call(f)},finished:finish,spectator:on_spectator)
      end
    end
    def frame(background:false)
      return if @closed
      @bank&.warm(2)
      if @host
        @field&.introduce unless background
        @battle.frame(background:background)
        @radio.tick
      else
        @guest.frame(background:background)
      end
    end
    def attach(form)
      raise 'battle closed' if @closed
      require_relative '../realtime/progress'
      @progress ||= GameRoomRealtime::Progress.new(program:@program,clock:@clock,key:[@match,@viewer]) { |bg| frame(background:bg) }
      @progress.attach(form)
    end
    def silence
      @battle&.silence
      @guest&.silence
    end
    def close
      return if @closed
      @closed=true
      @progress&.close
      @battle&.close
      @guest ? @guest.close : @radio.close
      @bank&.close
    end
  end
end
