# frozen_string_literal: true
require_relative 'soundscape'
require_relative '../game_room_ui'
require_relative '../realtime/progress'

module GameRoomPowerEmpires
  class RecordingPlayer
    using GameRoomLocalization::Translations
    attr_reader :position,:playing
    def initialize(program,doc,bank:nil,clock:-> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },voice:nil)
      @states=doc.respond_to?(:field_states) ? doc.field_states : {}
      @program,@rows,@duration=program,doc['timeline'],doc['metadata'].fetch('duration_ms')
      # Prepare just the one-shots on this recording, including foreign actors.
      # Ambience opens its own spatial voices when an event refers to them.
      ids=doc.respond_to?(:field_sound_ids) ? doc.field_sound_ids :
        @rows.filter_map { |r| d=r['data']; d['id'] if d['op']=='sound' }.uniq
      @bank=bank || Bank.new(program,ids:ids.filter_map { |id| Cues.current_sound(id) }.uniq)
      @clock=clock; @say=voice || ->(line){ speak(line.dup) }
      @cursor=@position=0; @active={}; @pending={}; @playing=false; @primed=false
    end
    def toggle
      return if @valid && !@valid.call
      if @playing
        @playing=false
        @bank.silence
      else
        seek(0) if @position>=@duration && !@draining
        @origin=@clock.call-@position/1000.0
        @playing=true
        revive
      end
    end
    def seek(ms)
      return if @valid && !@valid.call
      @position=ms.clamp(0,@duration)
      @draining=false
      @cursor=@rows.bsearch_index { |r| r['t']>=@position } || @rows.size
      @active.clear; @pending.clear; @bank.silence
      # Only lasting loops are reconstructed. Speech and shots from before
      # the requested position must not all be replayed at once.
      base=[@cursor-1,0].max.div(512)*512
      if @states.key?(base)
        @active.merge!(@states[base])
      else
        base=0
      end
      (base...@cursor).each do |i|
        d=@rows[i]['data']; k=d['key']; next unless k
        if d['op']=='ambient' && d['loop'] then @active[k]=d
        else @active.delete(k) end
      end
      @origin=@clock.call-@position/1000.0
      revive if @playing
    end
    def tick(background:false)
      if !@primed
        @primed=@bank.warm(4); @origin=@clock.call-@position/1000.0
        return
      end
      if background
        unless @covered
          @covered=@clock.call; @bank.silence
        end
        return
      elsif @covered
        @origin=@clock.call-@position/1000.0; @covered=nil
        revive if @playing
      end
      return unless @playing
      target=[((@clock.call-@origin)*1000).round,@duration].min
      @bank.warm(2)
      @pending.delete_if { |_,d| emit(d,true) }
      count=0
      while (row=@rows[@cursor]) && row['t']<=target && count<64
        d=row['data']
        case d['op']
        when 'sound'
          if (id=Cues.current_sound(d['id']))
            shift=d['semitones'] || Cues::COUNT_SHIFTS_BY_ID[id]&.first
            @bank.play(id,d['pan'],d['gain'],offset:d['xy'],semitones:shift)
          end
        when 'voice' then @say.call(d['text'])
        when 'ambient'
          @active[d['key']]=d
          if emit(d)
            @pending.delete(d['key'])
          else
            @pending[d['key']]=d
          end
        when 'drop'
          @active.delete(d['key']); @pending.delete(d['key']); @bank.keep_ambient(@active.keys)
        end
        @cursor+=1; count+=1
      end
      # A dense frame is capped at 64 rows. Keep the position on the last
      # row played so seeking and pausing stay in step with the cursor.
      @draining=(row=@rows[@cursor]) && row['t']<=target
      @position=@draining ? @rows[@cursor-1]['t'] : target
      if @cursor==@rows.size && target>=@duration
        @playing=false; @bank.keep_ambient([])
      end
    end
    def show(valid: -> { true })
      @valid=valid
      return unless valid.call
      field=Button.new(_('Replay player')); close=Button.new(_('Close'))
      form=GameRoomUI::Form.new([field,close],program:@program,quiet:true)
      form.close_unless(&valid)
      form.cancel_button=close; close.on(:press) { form.resume }
      field.on(:press) { toggle }
      field.on(:key_left) { seek(@position-5000) }; field.on(:key_right) { seek(@position+5000) }
      field.on(:key_home) { seek(0) }; field.on(:key_end) { seek(@duration) }
      field.bind_context do |menu|
        menu.option(@playing ? _('Pause') : _('Play')) { toggle }
        menu.option(_('Back five seconds')) { seek(@position-5000) } if @position.positive?
        menu.option(_('Forward five seconds')) { seek(@position+5000) } if @position<@duration
      end
      progress=GameRoomRealtime::Progress.new(program:@program,clock:@clock,key:[:power_empires_playback,object_id]) do |bg|
        if valid.call
          tick(background:bg)
        else
          progress.timer.stop
          @playing=false
          @bank.silence
        end
      end
      progress.attach(form); toggle; form.wait
    ensure
      progress&.close; @bank.close
    end
    private
    def revive
      @pending=@active.select { |_,d| d['loop'] }
    end
    def emit(d,restart=false)
      id=Cues.current_sound(d['id'])
      return true unless id
      @bank.ambient(d['key'],id,*d['xy'],d['gain'],looped:d['loop'],start:restart || d['start'])
    end
  end
end
