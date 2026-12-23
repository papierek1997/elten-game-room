# frozen_string_literal: true
require_relative 'campaign'

module GameRoomPowerEmpires
  # The same quarter-second world clock drives a local campaign and a hosted
  # battle. Menus do not reset it; a suspended OS process never makes the
  # game resolve minutes of unseen combat in one frame.
  class Battle
    STEP = 0.25
    MAX_CATCH_UP = 4
    attr_reader :world
    def self.skirmish(layout:,accounts:,bots:{},seed:1,teams:nil,**args)
      names=accounts.dup.freeze
      raise ArgumentError,'duplicate seats' unless names.all? { |n| n.is_a?(String) && !n.empty? } &&
        names.map(&:downcase).uniq.size==names.size
      create=Scenarios.skirmish(layout,names.size,seed:seed,speed:args.fetch(:speed,1))
      world=World.new(**create,teams:teams)
      slots=Commander.planning_slots(bots.keys,seed)
      ai=bots.map do |seat,level|
        Commander.new(Seat.new(world,seat),difficulty:level,seed:seed+seat,slot:slots[seat])
      end
      new(world,advance: -> { ai.each(&:update); world.step },**args)
    end
    def self.campaign(mission,seed:1,**args)
      story=Campaign.open(mission,seed:seed)
      new(story.world,advance:story.method(:step),**args)
    end
    def initialize(world,advance:,clock: -> {Process.clock_gettime(Process::CLOCK_MONOTONIC)},finished: ->(_side){},speed:1)
      @step=STEP/speed if [0.5,1,2,4].include?(speed)
      raise ArgumentError,'invalid battle speed' unless @step
      @world,@advance,@clock,@finished=world,advance,clock,finished
      @last,@debt,@done=nil,0.0,false
    end
    def seat(number); Seat.new(@world,number); end
    def listen(seat,field:,mix:nil)
      raise ArgumentError,'unknown seat' unless @world.summary(seat)
      @listener,@field,@mix=seat,field,mix
      @world.audio_listener(seat,field.listener_sector) if mix
      # Opening a new view is not a request to play the preceding fight.
      @world.take_activity(seat)
      @world.take_events(seat)
    end
    # Keep the fractional step earned before the pause, not the elapsed
    # pause itself. Normal frames, including background ones, still catch up.
    def resume_clock
      @last=@clock.call
    end
    def frame(background:false)
      return 0 if @done || @closed
      now=@clock.call
      @world.audio_listener(@listener,@field.listener_sector) if @mix && @field
      if @last.nil?
        @last=now
        return 0
      end
      delta=now-@last
      @last=now
      @debt=(@debt+delta.clamp(0.0,@step*MAX_CATCH_UP)).clamp(0.0,@step*MAX_CATCH_UP)
      count=0
      while @debt>=@step
        @debt-=@step
        @advance.call
        count+=1
        break unless @world.outcome.nil?
      end
      if count.positive? && @field
        @field.follow_frame(audible:!background) if @field.respond_to?(:follow_frame)
        @field.receive_notices(@world.take_events(@listener),tick:@world.tick,audible:!background)
        sounds=@world.take_activity(@listener)
        at=@field.listener_sector if @mix
        full=@field.respond_to?(:practice_view?) && @field.practice_view?
        sounds=@world.observe_audio("local-practice-#{@listener}",nil,0,at) if @mix && full
        @mix&.render(sounds,tick:@world.tick,listener:at,audible:!background)
        if @mix.respond_to?(:ambience)
          point=@mix.listener_point if @mix.respond_to?(:listener_point)
          @mix.ambience(background ? [] : @world.ambient_sources(@listener,at,point,omniscient:full),tick:@world.tick,listener:at,audible:!background)
        end
      end
      unless @world.outcome.nil?
        @done=true
        @field.finish_notices(audible:!background) if @field.respond_to?(:finish_notices)
        @mix.quiet_ambient if @mix.respond_to?(:quiet_ambient)
        @mix&.signal(:defeat) if !background && @listener && @world.defeated?(@listener)
        @finished.call(@world.outcome)
      end
      count
    end

    def attach(program,form,key:)
      require_relative '../realtime/progress'
      raise 'battle closed' if @closed
      @progress ||= GameRoomRealtime::Progress.new(program:program,clock:@clock,key:key) { |bg| frame(background:bg) }
      @progress.attach(form)
    end
    def detach; @progress&.detach; end
    def silence; @mix.quiet_ambient if @mix.respond_to?(:quiet_ambient); end
    def close
      return if @closed
      @closed=true
      @progress&.close
      @mix.quiet_ambient if @mix.respond_to?(:quiet_ambient)
      @field=@mix=@progress=nil
    end
  end
end
