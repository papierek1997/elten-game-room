# frozen_string_literal: true
require_relative 'remote_seat'

module GameRoomPowerEmpires
  # Uses precisely the same playfield as the host. Data transfer and orders
  # keep running behind chat, but only the foreground may announce replies.
  class GuestBattle
    attr_reader :field,:seat
    def initialize(radio,clock:,mix:nil,make_field:,ready:,finished:,spectator: -> {},speed:1)
      @radio,@mix,@make_field,@ready,@finished,@spectator=radio,mix,make_field,ready,finished,spectator
      @clock,@ambient_step=clock,AMBIENT_STEP/speed
      @seat=RemoteSeat.new(radio,clock:clock)
    end
    def frame(background:false)
      return if @closed || @done
      @radio.tick
      @seat.refresh
      if @seat.observer? && !@seat.spectating?
        silence
        @spectator.call unless @watching
        @watching=true
        unless @seat.public_result.nil?
          @done=true
          @finished.call(@seat.public_result)
        end
        return
      end
      unless @seat.ready?
        @mix.quiet_ambient if @mix.respond_to?(:quiet_ambient)
        @ambient_key=nil
        return
      end
      unless @field
        @mix=@mix.call(@seat.width) if @mix.respond_to?(:call)
        @field=@make_field.call(@seat,@mix)
        @ready.call(@field)
      end
      @field.remote_frame(audible:!background)
      at=@field.listener_sector if @mix
      if @mix
        if @seat.spectating? || @seat.practice_view?
          @radio.present_audio(@mix,listener:at,audible:false)
          @seat.present_observation_audio(@mix,listener:at,audible:!background)
        else
          @radio.present_audio(@mix,listener:at,audible:!background)
        end
      end
      if @mix.respond_to?(:ambience)
        tick=(@clock.call/@ambient_step).floor
        point=@mix.listener_point if @mix.respond_to?(:listener_point)
        key=[tick,at,point,background]
        if key!=@ambient_key
          @mix.ambience(background ? [] : @seat.ambient_sources(at,point),tick:tick,listener:at,audible:!background)
          @ambient_key=key
        end
      end
      unless @seat.summary[:outcome].nil?
        @done=true
        @field.finish_notices(audible:!background) if @field.respond_to?(:finish_notices)
        @mix.quiet_ambient if @mix.respond_to?(:quiet_ambient)
        @mix&.signal(:defeat) if !background && @seat.defeated?
        @finished.call(@seat.summary[:outcome])
      end
    end
    def silence; @mix.quiet_ambient if @mix.respond_to?(:quiet_ambient); end
    def close
      return if @closed
      @closed=true
      @mix.quiet_ambient if @mix.respond_to?(:quiet_ambient)
      @radio.close
    end
    AMBIENT_STEP=0.25
  end
end
