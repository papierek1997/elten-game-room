# frozen_string_literal: true
require_relative 'battle'
require_relative 'guest_battle'
require_relative 'hosted_match'
require_relative 'soundscape'
require_relative 'frame_diagnostics'

module GameRoomPowerEmpires
  # Boundary between an already-confirmed Power Games table and its battle.
  # It never owns table discovery, invitations or result storage. A receiving
  # account may present the outcome but cannot commit a second result.
  class TableBattle
    attr_reader :field,:authority,:radio,:guest
    def initialize(program:,match_key:,owner:,viewer:,accounts:,layout:,seed:,members:,make_field:,
      on_field:,on_result:,publish_result:,on_spectator: -> {},teams:nil,bots:{},spectators:false,bank:nil,authority:nil,
      clock: -> {Process.clock_gettime(Process::CLOCK_MONOTONIC)},channel:nil,speed:1)
      @program,@match,@viewer,@clock,@bank=program,match_key,viewer,clock,bank
      @diagnostics=FrameDiagnostics.new
      @host=viewer.casecmp?(owner)
      names=accounts.map(&:downcase)
      raise ArgumentError,'bots outside confirmed seats' unless bots.all? { |s,d| s.is_a?(Integer) &&
        s.between?(0,names.size-1) && Commander::INTERVAL.key?(d) }
      raise ArgumentError,'a non-owner cannot run the world' if !@host && authority
      @authority=@host ? (authority || HostedMatch.new(match_id:match_key,layout:layout,seed:seed,
        accounts:accounts,owner:owner,teams:teams,bots:bots,spectators:spectators,speed:speed)) : nil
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
          @observer=GuestBattle.new(LocalObservation.new(@authority,viewer),clock:clock,mix:@mix_for,
            make_field:make_field,ready:->(f){@field=f;on_field.call(f)},finished:->(_){},spectator:on_spectator,speed:speed)
        end
      else
        @guest=GuestBattle.new(@radio,clock:clock,mix:@mix_for,make_field:make_field,speed:speed,
          ready:->(f){@field=f;on_field.call(f)},finished:finish,spectator:on_spectator)
      end
    end
    def frame(background:false)
      return if @closed
      @diagnostics.begin_frame(@authority&.world&.tick || @guest&.seat&.summary&.[](:tick))
      @diagnostics.measure('audio_loading') { @bank&.warm(2) }
      if @host
        @diagnostics.measure('simulation_and_presentation') { @battle.frame(background:background) }
        @diagnostics.measure('network') { @radio.tick }
        @observer&.frame(background:background)
      else
        @diagnostics.measure('guest_frame') { @guest.frame(background:background) }
      end
    end
    def attach(form)
      raise 'battle closed' if @closed
      require_relative '../realtime/progress'
      @progress ||= GameRoomRealtime::Progress.new(program:@program,clock:@clock,key:[@match,@viewer]) { |bg| frame(background:bg) }
      @progress.attach(form)
    end
    # Map orders bypass the common turn-based action dispatcher. Stop both
    # the host's direct actions and new submissions to the guest queue.
    def table_paused=(paused)
      @authority.table_paused=paused if @authority
      @guest.seat.table_paused=paused if @guest
      paused ? silence : @battle&.resume_clock
    end
    def silence
      @battle&.silence
      @guest&.silence
      @observer&.silence
    end
    def close
      return if @closed
      @closed=true
      @progress&.close
      @battle&.close
      @guest ? @guest.close : @radio.close
      @observer&.close
      @bank&.close
      if @program.respond_to?(:write_json)
        begin
          report=@diagnostics.report
          report[:notices]=@field.notice_diagnostics if @field&.respond_to?(:notice_diagnostics)
          @program.write_json('power_empires_diagnostics.json',report)
        rescue IOError,SystemCallError => error
          Log.warning("Power Empires diagnostics unavailable: #{error.class}") if defined?(Log)
        end
      end
    end
  end
end
