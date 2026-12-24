# frozen_string_literal: true
require_relative 'cues'
require_relative 'terrain'
require_relative '../game_sound_output'
require_relative '../game_spatial_sound'
require_relative '../game_room_localization'

module GameRoomPowerEmpires
  # SoundRTS stereo(): equal-power left/right gains, distance in metres and
  # a quieter rear hemisphere. ELTEN takes channel balance and master gain.
  module Stereo
    def self.mix(dx,dy,metres,no_distance:false)
      length=Math.hypot(dx,dy)
      side=length.zero? ? 0.0 : (dx/length).clamp(-1.0,1.0)
      left=Math.sin((1-side)*Math::PI/4)
      right=Math.sin((1+side)*Math::PI/4)
      peak=[left,right].max
      balance=(right-left)/peak
      level=peak/(no_distance ? 1.0 : [1.0,length*metres].max)
      level/=no_distance ? 1.3 : 2.0 if dy>0
      [balance,level]
    end
  end

  # Owns only the RTS handles. Decode a limited number per loading step,
  # never during movement, combat, or just because the map cursor moved.
  class Bank
    attr_reader :missing
    attr_accessor :recorder
    def initialize(program,ids:nil,clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      ids||=Cues::BANKS.fetch(GameRoomLocalization.primary_language,Cues::BANKS.fetch('en'))
      @program,@handles,@missing = program,{},[]
      # A nearby ally can start the very same number as the listener.
      # Warm one independent voice per shared clip within the normal budget.
      @paired={}
      @queue=ids.uniq.each_slice(2).flat_map do |pair|
        pair + pair.select { |id| Cues::COUNT_SHIFTS_BY_ID[id]&.size==2 }
      end
      @ambient,@ambient_ids,@pending={},{},{}
      @extra,@wanted={},{}
      @active_effects={}.compare_by_identity
      @clock,@duck_until,@duck=clock,0.0,1.0
      @ambient_gains={}
    end
    def warm(count = 3)
      refresh_duck unless @closed
      return true if @closed || (@queue.empty? && @pending.empty? && @wanted.empty?)
      unless @pending.empty? || count.zero?
        key,(id,looped)=@pending.shift
        h=@program.create_sound_from_asset(Cues.name(id),loop:looped)
        if h && (!h.respond_to?(:opened?) || h.opened?)
          @ambient[key]=h
          @ambient_ids[key]=id
        else
          h&.close
          @missing << id unless @missing.include?(id)
        end
        count-=1
      end
      batch=@queue.shift(count)
      count-=batch.size
      batch.each do |id|
        h = @program.create_sound_from_asset(Cues.name(id))
        if h && (!h.respond_to?(:opened?) || h.opened?)
          if @handles.key?(id)
            @paired[id]=h
          else
            @missing.delete(id) unless @missing.empty?
            @handles[id]=h
          end
        else
          h&.close
          @missing << id unless @handles.key?(id) || @missing.include?(id)
        end
      end
      if count.positive? && @queue.empty? && !@wanted.empty?
        id,_=@wanted.shift
        voices=(@extra[id] ||= [])
        h=@program.create_sound_from_asset(Cues.name(id))
        if h && (!h.respond_to?(:opened?) || h.opened?)
          voices << h
        else
          h&.close
        end
      end
      @queue.empty? && @pending.empty? && @wanted.empty?
    end
    def play(id, pan, gain, offset:nil, semitones:nil)
      h = @handles[id]
      return false unless h
      key = Cues.name(id)
      return false if @program.respond_to?(:game_room_sound_enabled?,true) && !@program.send(:game_room_sound_enabled?,key)
      recorded_gain=gain if @recorder
      # Record the spatial gain only. Live audio and replays both pass
      # through this bank, before the user's volume and speech ducking.
      if (trim=Cues::COUNT_GAIN[id])
        gain=[gain*trim,1.0].min
      end
      gain *= @program.send(:game_room_sound_volume,key) if @program.respond_to?(:game_room_sound_volume,true)
      return false if gain <= 0
      # The two trumpet calls share one voice. An incoming alarm can
      # replace a charge already playing, including during replay.
      if id==Cues::EVENTS[:offensive_signal].first
        alarm=@handles[Cues::EVENTS[:attack_alert].first]
        return false if alarm.respond_to?(:playing?) && alarm.playing?
        return false if h.respond_to?(:playing?) && h.playing?
      elsif id==Cues::EVENTS[:attack_alert].first
        charge=@handles[Cues::EVENTS[:offensive_signal].first]
        if charge.respond_to?(:playing?) && charge.playing? && charge.respond_to?(:stop)
          charge.stop
          @active_effects.delete(charge)
        end
        return false if h.respond_to?(:playing?) && h.playing?
      end
      if h.respond_to?(:playing?) && h.playing?
        spare=@paired[id]
        spare=Array(@extra[id]).find { |v| !v.playing? } if !spare || spare.playing?
        unless spare
          @wanted[id]=true if Array(@extra[id]).size<2 && @extra.values.sum(&:size)+@wanted.size<20
          return false
        end
        h=spare
      end
      if @recorder
        data={'id'=>id,'pan'=>pan,'gain'=>recorded_gain,'xy'=>offset}
        data['semitones']=semitones if semitones
        @recorder.field('sound',data)
      end
      GameRoomSoundOutput.apply(@program,h,gain*@duck,restart:true)
      place(h,pan,offset)
      h.position = 0
      if Cues::COUNT_SHIFTS_BY_ID.key?(id) && h.respond_to?(:basefrequency) && h.respond_to?(:frequency=)
        base=h.basefrequency.to_f
        h.frequency=base*Cues::COUNT_RATES.fetch(semitones,1.0) if base.positive?
      end
      h.play
      @active_effects.delete_if { |voice,_| voice.respond_to?(:playing?) && !voice.playing? } if @active_effects.size>=16
      @active_effects[h]=gain
      true
    end
    def keep_ambient(keys)
      if @recorder && @record_ambient
        @record_ambient.delete_if do |k,(id,_)|
          next false if keys.include?(k)
          @recorder.field('drop',{'key'=>id})
          true
        end
      end
      @pending.delete_if { |key,_| !keys.include?(key) }
      @ambient.delete_if do |key,h|
        next false if keys.include?(key)
        h.close
        @ambient_ids.delete(key)
        @ambient_gains.delete(key)
        true
      end
    end
    # Each landmark owns a voice, even if two buildings use the same asset.
    # Opening is deferred to the existing warm-up budget, never to a keypress.
    def ambient(key,id,dx,dy,gain,looped:,start:)
      return false if @closed || @missing.include?(id)
      asset=Cues.name(id)
      if @program.respond_to?(:game_room_sound_enabled?,true) && !@program.send(:game_room_sound_enabled?,asset)
        h=@ambient.delete(key)
        h&.close
        @ambient_ids.delete(key)
        @ambient_gains.delete(key)
        if @recorder && (record=@record_ambient&.delete(key))
          @recorder.field('drop',{'key'=>record.first})
        end
        @pending.delete(key)
        return false
      end
      h=@ambient[key]
      # A loop has no next firing time. A replacement voice opened after
      # re-enabling a sound still needs its first play, even in the same sector.
      start=true if looped && !@ambient_gains.key?(key)
      running = h && start && h.respond_to?(:playing?) && h.playing?
      if h && start && !running && @ambient_ids[key]!=id
        h.close
        @ambient.delete(key)
        @ambient_ids.delete(key)
        @ambient_gains.delete(key)
        h=nil
      end
      unless h
        @pending[key] ||= [id,looped]
        return false
      end
      if @recorder
        @record_ambient||={}
        pair=@record_ambient[key] ||= [@next_record_source=(@next_record_source || 0)+1,nil]
        state=[id,dx.round(3),dy.round(3),gain.round(3),looped]
        if state!=pair[1] || start && !running
          @recorder.field('ambient',{'key'=>pair[0],'id'=>id,'xy'=>state[1,2],'gain'=>state[3],'loop'=>!!looped,'start'=>!!(start && !running)})
          pair[1]=state
        end
      end
      gain *= @program.send(:game_room_sound_volume,asset) if @program.respond_to?(:game_room_sound_volume,true)
      @ambient_gains[key]=[gain,looped]
      GameRoomSoundOutput.apply(@program,h,gain*@duck,continuous:looped,restart:start && !running)
      place(h,Stereo.mix(dx,dy,1,no_distance:true).first,[dx,dy])
      return :busy if running
      if start
        h.position=0
        h.play
      end
      true
    end
    def silence
      keep_ambient([])
      silence_effects
    end
    # A short notice gets room above effects without blocking input or audio.
    # The existing frame owner restores the mix; no timer or speech patch.
    def protect_notice
      return if @closed
      @duck_until=@clock.call+2.0
      refresh_duck
    end
    def silence_effects
      @active_effects.each_key { |h| h.stop if h.respond_to?(:stop) }
      @active_effects.clear
    end
    def close
      @closed=true
      keep_ambient([])
      @handles.each_value(&:close)
      @paired.each_value(&:close)
      @paired.clear
      @extra.each_value { |list| list.each(&:close) }
      @extra.clear
      @wanted.clear
      @active_effects.clear
      @handles.clear
      @queue.clear
    end
    private
    def refresh_duck
      factor=@clock.call<@duck_until ? 0.2 : 1.0
      return if factor==@duck
      @duck=factor
      @active_effects.delete_if do |voice,gain|
        next true if voice.respond_to?(:playing?) && !voice.playing?
        GameRoomSoundOutput.apply(@program,voice,gain*@duck)
        false
      end
      @ambient.each do |key,voice|
        gain,looped=@ambient_gains[key]
        GameRoomSoundOutput.apply(@program,voice,gain*@duck,continuous:looped) if gain
      end
    end
    # Grid row zero is north. ELTEN's FORWARD vector is negative Z, so a
    # source one row above the listener must use negative Z too.
    def place(h,pan,offset)
      if offset && h.respond_to?(:spatial_position=) && @program.respond_to?(:game_room_hrtf?,true) &&
          @program.send(:game_room_hrtf?,'power_empires') && GameRoomSpatialSound.engine_ready?
        dx,dy=offset
        length=[1.0,Math.sqrt(dx*dx+dy*dy)].max
        position=[dx/length,0.0,dy/length]
        h.spatial_position=position unless h.respond_to?(:spatial_position) && h.spatial_position==position
      else
        h.despatialize if h.respond_to?(:spatial?) && h.spatial?
        h.pan=pan
      end
    end
  end

  class Soundscape
    # On deliberate inspection only. A remembered or unexplored sector is
    # silent: sounds must not reveal a structure that was built out of sight.
    LANDMARKS = Cues::BUILDING_VOICES
    LANDSCAPE = Cues::TERRAIN_VOICES.merge(pass: :passage,bridge: :bridge).freeze
    attr_reader :listener_point
    attr_accessor :sector_metres,:immersed
    def initialize(bank, width, rng: Random.new,language:GameRoomLocalization.primary_language)
      @bank,@width,@rng = bank,width,rng
      @recent = {}
      @gain=1.0
      @local_actor=Cues::ACTOR_OFFSETS[language]
      @actor_offset=@local_actor || 0
      @sector_metres=12
      self.heading=0
      @last_tick = -1
      @ambient={}
      self.listener_point=nil
    end
    def listener_point=(point)
      @listener_point=point
      @ear_x,@ear_y=point ? Terrain.offset(point) : [0.0,0.375]
    end
    def volume=(percent); @gain=percent.clamp(0,100)/100.0; end
    def protect_notice; @bank.protect_notice if @bank.respond_to?(:protect_notice); end
    def heading=(eighths)
      rad=(eighths%8)*Math::PI/4
      @cos,@sin=Math.cos(rad),Math.sin(rad)
    end
    def relative(dx,dy)
      dy*=0.5 unless @immersed
      [dx*@cos+dy*@sin,dy*@cos-dx*@sin]
    end
    private :relative
    def quiet_ambient
      @ambient.clear
      @bank.keep_ambient([])
    end
    def change_sector
      @bank.silence_effects
    end
    def ambience(rows,tick:,listener:,audible:true)
      return quiet_ambient unless audible
      keep=[]
      rows.each do |s,code,point|
        cue=Cues::AMBIENT[code]
        next unless cue
        terrain=Cues::TERRAIN_VOICES.value?(cue)
        looped=Cues::LOOPS.include?(cue)
        key=terrain && looped ? cue : [s,cue,point]
        keep << key
        period=case cue
        when :meadow then 6
        when :town,:great_hall,:keep,:castle,:watchtower,:scout_watch,:cannon_watch,:forest,:dragon,:corpse,:zombie,:own_zombie,:skeleton then 24
        when :siege_idle then 36
        else 60
        end
        state=@ambient[key] ||= {due:tick+(looped ? 0 : @rng.rand(period)),playing:false}
        lx,ly=Terrain.offset(point)
        dx=s%@width-listener%@width+lx-@ear_x
        dy=s/@width-listener/@width+ly-@ear_y
        start=tick>=state[:due]
        next unless start || state[:playing]
        if start && !state[:next]
          ids=Cues::EVENTS.fetch(cue)
          silences=%i[meadow corpse].include?(cue) ? 10 : (cue==:forest ? 2 : 0)
          pick=@rng.rand(ids.length+silences)
          if pick>=ids.length
            state[:due]=tick+interval(period)
            start=false
          else
            state[:next]=ids[pick]
          end
        end
        next unless start || state[:playing]
        dx,dy=relative(dx,dy)
        gain=Stereo.mix(dx,dy,@sector_metres).last
        gain*=0.5 if cue==:fire_low
        played=@bank.ambient(key,state[:next] || state[:id],dx,dy,gain*@gain,looped:looped,start:start)
        if played==true && start
          state[:playing]=true
          state[:id]=state.delete(:next)
          state[:due]=looped ? Float::INFINITY : tick+interval(period)
        end
      end
      @ambient.keep_if { |k,_| keep.include?(k) }
      @bank.keep_ambient(keep)
    end
    def interval(period)
      @rng.rand((period*4/5)..(period*6/5))
    end
    private :interval
    def signal(cue,gain=0.8)
      return unless Cues::EVENTS.key?(cue)
      id=Cues::EVENTS.fetch(cue).sample(random:@rng)
      id if @bank.play(id,0.0,gain*@gain)
    end
    def mark_target(point)
      return if point.nil?
      x,y=Terrain.offset(point)
      # The positional target beep is deliberately unattenuated by distance;
      # unlike ambience, upstream does not flatten the marker's Y coordinate.
      x,y=x-@ear_x,y-@ear_y
      dx,dy=x*@cos+y*@sin,y*@cos-x*@sin
      pan,level=Stereo.mix(dx,dy,1,no_distance:true)
      @bank.play(Cues::EVENTS.fetch(:target).first,pan,@gain*level,offset:[dx,dy])
    end
    # A private receipt, not a world event. Nearby actors speak from their
    # position; a distant acknowledgement comes from the small overview map.
    def order_reply(ok,source,listener,language,height)
      ids=ok ? Cues::ACTORS[language] : Cues::EVENTS[:order_denied]
      return false unless ids && source
      sector,point=source
      x=sector%@width-listener%@width
      y=sector/@width-listener/@width
      if x.abs<=1 && y.abs<=1
        px,py=Terrain.offset(point || Terrain::CENTER)
        dx,dy=relative(x+px-@ear_x,y+py-@ear_y)
        scale=@sector_metres
      else
        dx,dy=x*6.0/@width,y*3.0/height
        scale=1
      end
      pan,gain=Stereo.mix(dx,dy,scale)
      @bank.play(ids.sample(random:@rng),pan,gain*@gain,offset:[dx,dy])
    end
    def render(activity, tick:, listener:, audible: true)
      return [] unless tick > @last_tick
      @last_tick = tick
      @recent.delete_if { |_,at| tick-at >= 8 }
      return [] unless audible
      ranked = activity.uniq.filter_map do |sector,cue,point|
        next unless Cues::EVENTS.key?(cue) && sector.is_a?(Integer) && sector >= 0
        lx,ly=Terrain.offset(point || Terrain::CENTER)
        dx=sector%@width-listener%@width+lx-@ear_x
        dy=sector/@width-listener/@width+ly-@ear_y
        distance=Math.sqrt(dx*dx+dy*dy)
        importance = Cues::PRIORITY.fetch(cue,1)
        # Only alerts travel on the overview map. Production counting, blows
        # and movement belong to the current square and its eight neighbours.
        next if importance<8 && ((sector%@width-listener%@width).abs>1 || (sector/@width-listener/@width).abs>1)
        [importance,distance,sector,dx,dy,cue,point || Terrain::CENTER]
      end.sort_by { |importance,distance,sector,_,_,cue| [-importance,distance,sector,cue.to_s] }
      urgent,ordinary=ranked.partition { |row| row[0]>=8 }
      moving,other=ordinary.partition { |row| Cues::MOVEMENT.include?(row[5]) }
      ranked=urgent+moving+other
      selected = []
      movement_played=false
      ranked.each do |importance,distance,sector,dx,dy,cue,point|
        next if cue==:offensive_signal && selected.any? { |r| r[2]==:attack_alert || r[2]==:offensive_signal }
        movement=Cues::MOVEMENT.include?(cue)
        next if movement && movement_played
        key=[sector,cue,point.div(101).div(20), (point%101).div(20)]
        next if tick-@recent.fetch(key,-8)<(importance>=8 ? 8 : 2)
        counting=Cues::COUNT_RECORDINGS[cue]
        id = counting ? counting+@actor_offset : Cues::EVENTS.fetch(cue).sample(random:@rng)
        if Cues::FIELD_ACTORS.include?(id)
          if @local_actor
            id+=@local_actor
          elsif cue==:own_loss || cue==:other_loss
            id=1051
          else
            next # No recorded actor in this language. The owner still receives the localized ready message.
          end
        end
        dx,dy=relative(dx,dy)
        pan,level=Stereo.mix(dx,dy,importance>=8 ? 6.0/(@width+1) : @sector_metres)
        next if level<0.02
        if counting
          next unless @bank.play(id,pan,@gain*level,offset:[dx,dy],semitones:Cues::COUNT_PITCH.fetch(cue))
        else
          next unless @bank.play(id,pan,@gain*level,offset:[dx,dy])
        end
        @recent[key]=tick
        selected << [importance,sector,cue,id]
        movement_played=true if movement
        break if selected.size==8
      end
      selected
    end
  end
end
