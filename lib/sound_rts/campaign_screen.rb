# frozen_string_literal: true
require_relative 'journey'
require_relative 'results'
require_relative 'field_recording'
require_relative 'battle'
require_relative 'playfield'
require_relative 'soundscape'
require_relative '../game_room_ui'
require_relative '../realtime/progress'

module GameRoomRTS
  # Single player. Advancing the actual mission (including opponents) and
  # recording its outcome are separate from selection, speech and refocusing.
  class CampaignScreen
    using GameRoomLocalization::Translations
    attr_reader :recording
    def initialize(program,account:,choose:nil,say:nil,confirm_action:nil,rules:nil,speed:1,game:nil)
      @program=program
      @presentation=PresentationSettings.new(program)
      @speed,@account,@game=speed,account,game
      @rules=rules
      @journey=Journey.new(program,account)
      @choose=choose || ->(title,labels,index) { GameRoomUI.choose_index(title,labels,program:program,index:index) }
      @say=say || ->(line){ speak(line) }
      @confirm=confirm_action || ->(line){ confirm(line.dup) }
    end
    def show
      loop do
        options=@journey.choices
        labels=options.map do |id|
          title=stage_title(id)
          @journey.completed?(id) ? (_('%{mission}, completed') % {mission:title}) : title
        end
        index=@choose.call(_('Campaign missions'),labels,options.index(@journey.recommended))
        break unless index.is_a?(Integer) && index.between?(0,options.size-1)
        run(options.fetch(index))
      end
      @say.call(_('Campaign progress could not be saved.')) unless @journey.save
    end

    def run(id)
      snapshot=@journey.checkpoint(id)
      if snapshot
        choice=@choose.call(stage_title(id),[_('Resume saved mission'),_('Restart mission')],0)
        return if choice.nil?
        snapshot=nil unless choice==0
      end
      begin
        story=@journey.start(id,snapshot:snapshot)
      rescue MissionJournal::Invalid,ArgumentError,KeyError
        @say.call(_('The saved mission could not be read. Choose Restart mission to play from the beginning.'))
        return
      end
      begin
        field=bank=battle=nil
        @recording=nil
        capture_started=false
        clock=-> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
        announce=->(line){ @recording&.field('voice','text'=>line); @say.call(line) }
        bank=Bank.new(@program)
        mix=Soundscape.new(bank,story.world.map.width)
        field=Playfield.new(story.journal.controller,announce:announce,
          choose:->(title,options){ @choose.call(title,options,0) },
          objective:story.method(:goal),opening:(story.opening unless snapshot),confirm:@confirm,soundscape:mix,presentation:@presentation,program:@program)
        leave=Button.new(_('Leave mission'))
        save=Button.new(_('Save mission'))
        save.on(:press) { @say.call(@journey.save_mission ? _('Mission saved.') : _('The mission could not be saved.')) }
        replay=Button.new(_('Save battle replay')) if @game
        replay&.on(:press) { @program.save_audio_history(self) }
        fields=[field.grid,save,replay,leave].compact
        form=GameRoomUI::Form.new(fields,program:@program,quiet:true)
        form.extend(MapTabRouting)
        form.game_room_background_help_enabled=true
        form.cancel_button=leave
        GameRoomRules.bind_ctrl_f1(form,fields,&@rules) if @rules
        leave.on(:press) do
          if story.world.outcome || story.journal.loading?
            form.resume
          else
            decision=@choose.call(_('Leave mission'),[_('Return to mission'),_('Save and leave'),_('Leave without saving')],0)
            if decision==2 || decision==1 && @journey.save_mission
              form.resume
            elsif decision==1
              @say.call(_('The mission could not be saved.'))
            end
          end
        end
        battle=Battle.new(story.world,advance:story.method(:step),speed:@speed,finished:->(_side){ form.resume })
        battle.listen(0,field:field,mix:mix)
        # Decode a small batch per form update, never inside a key handler.
        progress=GameRoomRealtime::Progress.new(program:@program,key:[:sound_rts_campaign,id],
          clock:-> {Process.clock_gettime(Process::CLOCK_MONOTONIC)}) do |bg|
          bank.warm(2)
          if story.journal.loading?
            begin
              story.journal.advance
            rescue MissionJournal::Invalid
              @say.call(_('The saved mission could not be read. Choose Restart mission to play from the beginning.'))
              form.resume
            end
            next
          end
          unless capture_started
            capture_started=true
            @recording=FieldRecording.start(@program,@game,[@account],@account,!snapshot,clock) if @game
            bank.recorder=@recording
          end
          battle.frame(background:bg)
        end
        progress.attach(form)
        form.wait
      ensure
        progress&.close
        battle&.close
        bank&.close
        result=@journey.leave(story)
      end
      present_result(story, result, id)
      result
    end

    private
    def present_result(story, result, id)
      case result
      when :victory then @say.call(story.victory_text)
      when :unsaved_victory then @say.call(_('Mission complete. Campaign progress could not be saved.'))
      when :defeat then @say.call(_('Mission lost.'))
      end
      if story.world.outcome && !story.journal.loading?
        score=Results.text(story.world.summary(0)[:score]); @say.call(score)
        @recording&.field('voice','text'=>score) if score
        @recording&.field('end')
        if @recording && @choose.call(stage_title(id),[_('Close'),_('Save battle replay')],0)==1
          @program.save_audio_history(self)
        end
      end
    end

    def stage_title(id)
      stage=id==:outpost ? Campaign::OUTPOST : Campaign::STAGES.fetch(id)
      stage.name
    end
  end
end
