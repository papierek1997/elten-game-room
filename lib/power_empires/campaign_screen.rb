# frozen_string_literal: true
require_relative 'journey'
require_relative 'results'
require_relative 'result_readout'
require_relative 'field_recording'
require_relative 'battle'
require_relative 'playfield'
require_relative 'soundscape'
require_relative '../game_room_ui'
require_relative '../realtime/progress'

module GameRoomPowerEmpires
  # Single player. Advancing the actual mission (including opponents) and
  # recording its outcome are separate from selection, speech and refocusing.
  class CampaignScreen
    using GameRoomLocalization::Translations
    attr_reader :recording
    def initialize(program,account:,choose:nil,say:nil,say_automatically:nil,confirm_action:nil,rules:nil,speed:1,game:nil)
      @program=program
      @presentation=PresentationSettings.new(program)
      @speed,@account,@game=speed,account,game
      @valid=GameRoomUI.login_scope(program,user:account)
      @rules=rules
      @choose=choose || ->(title,labels,index) { GameRoomUI.choose_index(title,labels,program:program,index:index,valid:@valid) }
      @say=say || ->(line){ speak(line) }
      @say_automatically=say_automatically || ->(line){ speak(line,stop:false,break_sequence:false) }
      @confirm=confirm_action || ->(line){ confirm(line.dup) }
    end
    def show
      return unless @valid.call && journey
      while @valid.call
        options=@journey.choices
        labels=options.map do |id|
          title=stage_title(id)
          @journey.completed?(id) ? (_('%{mission}, completed') % {mission:title}) : title
        end
        index=@choose.call(_('Campaign missions'),labels,options.index(@journey.recommended))
        break unless index.is_a?(Integer) && index.between?(0,options.size-1)
        run(options.fetch(index))
      end
      @say.call(_('Campaign progress could not be saved.')) if @valid.call && !@journey.save
    end

    def run(id)
      return unless @valid.call && journey
      snapshot=chosen_snapshot(id)
      return if snapshot==:cancelled || !@valid.call
      story=start_story(id,snapshot)
      return unless story
      begin
        field=bank=battle=nil
        @recording=nil
        capture_started=false
        return :abandoned unless snapshot || present_briefing(story,id)
        clock=-> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
        announce=->(line){ @recording&.field('voice','text'=>line); @say.call(line) }
        automatic=->(line){ @recording&.field('voice','text'=>line); @say_automatically.call(line) }
        bank=Bank.new(@program)
        mix=Soundscape.new(bank,story.world.map.width)
        field=Playfield.new(story.journal.controller,announce:announce,announce_automatically:automatic,
          choose:->(title,options){ @choose.call(title,options,0) },
          objective:story.method(:goal),introduction:!!snapshot,confirm:@confirm,soundscape:mix,presentation:@presentation,program:@program)
        form = mission_form(story, field)
        battle=Battle.new(story.world,advance:story.method(:step),speed:@speed,finished:->(_side){ form.resume })
        battle.listen(0,field:field,mix:mix)
        # Decode a small batch per form update, never inside a key handler.
        progress=GameRoomRealtime::Progress.new(program:@program,key:[:power_empires_campaign,id],
          clock:-> {Process.clock_gettime(Process::CLOCK_MONOTONIC)}) do |bg|
          next unless @valid.call
          bank.warm(2)
          if story.journal.loading?
            begin
              deadline=clock.call+0.012
              story.journal.advance { clock.call>=deadline }
            rescue MissionJournal::Invalid
              @say.call(_('The saved mission could not be read. Choose Restart mission to play from the beginning.'))
              form.resume
            end
            next
          end
          unless capture_started
            capture_started=true
            @recording=FieldRecording.start(@program,@game,[@account],@account,!snapshot,clock) if @game
            @recording&.field('voice','text'=>story.briefing) unless snapshot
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
        result=@journey.leave(story) if @valid.call
      end
      return unless @valid.call
      present_result(story, result, id)
      result
    end

    private

    def mission_form(story, field)
      leave = Button.new(_('Leave mission'))
      save = Button.new(_('Save mission'))
      save.on(:press) do
        next unless @valid.call
        @say.call(@journey.save_mission ? _('Mission saved.') : _('The mission could not be saved.'))
      end
      replay = Button.new(_('Save battle replay')) if @game
      replay&.on(:press) { @program.save_audio_history(self) if @valid.call }

      fields = [field.grid, save, replay, leave].compact
      form = GameRoomUI::Form.new(fields, program: @program, quiet: true)
      form.extend(MapTabRouting)
      form.close_unless(&@valid)
      form.game_room_background_help_enabled = true
      form.cancel_button = leave
      GameRoomRules.bind_ctrl_f1(form, fields, &@rules) if @rules
      leave.on(:press) { request_mission_exit(story, form) }
      form
    end

    def request_mission_exit(story, form)
      return form.resume if story.world.outcome || story.journal.loading?

      options = [_('Return to mission'), _('Save and leave'), _('Leave without saving')]
      decision = @choose.call(_('Leave mission'), options, 0)
      return form.resume if !@valid.call || decision == 2
      return unless decision == 1

      if @journey.save_mission
        form.resume
      else
        @say.call(_('The mission could not be saved.'))
      end
    end

    # A damaged file must neither look like a fresh campaign nor be replaced.
    def journey
      @journey ||= Journey.new(@program,@account)
    rescue IOError
      @say.call(_('Campaign progress could not be read. The file has not been replaced.'))
      nil
    end

    def chosen_snapshot(id)
      snapshot=@journey.checkpoint(id) or return
      choice=@choose.call(stage_title(id),[_('Resume saved mission'),_('Restart mission')],0)
      return :cancelled if choice.nil?
      snapshot if choice==0
    rescue IOError
      @say.call(_('Saved missions could not be read. The file has not been replaced.'))
      :cancelled
    end

    def start_story(id,snapshot)
      @journey.start(id,snapshot:snapshot)
    rescue MissionJournal::Invalid,ArgumentError,KeyError
      @say.call(_('The saved mission could not be read. Choose Restart mission to play from the beginning.'))
      nil
    end

    def present_briefing(story,id)
      # No simulation, audio bank or progress owner exists while this form is
      # open. Enter deliberately starts the mission; no speech timer is guessed.
      text=GameRoomUI::HelpText.new(stage_title(id),
        type:EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine,text:story.briefing,quiet:true)
      start=Button.new(_('Start mission'))
      back=Button.new(_('Cancel'))
      form=GameRoomUI::Form.new([text,start,back],program:@program,quiet:true)
      form.close_unless(&@valid)
      form.accept_button=start
      form.cancel_button=back
      accepted=false
      start.on(:press) { accepted=true;form.resume }
      back.on(:press) { form.resume }
      form.wait
      accepted && @valid.call
    end

    def present_result(story, result, id)
      return unless story.world.outcome && !story.journal.loading?
      outcome=case result
      when :victory then story.victory_text
      when :unsaved_victory then _('Mission complete. Campaign progress could not be saved.')
      when :defeat then _('Mission lost.')
      end
      text=[outcome,Results.text(story.world.summary(0)[:score],acquisitions:story.world.unit_acquisitions(0))].compact.join("\n\n")
      @recording&.field('voice','text'=>text)
      @recording&.field('end')
      # One initial announcement joins the native queue after battle outcomes.
      # Refocusing or navigating the persistent text is still a manual read.
      summary=ResultReadout.new(stage_title(id),text:text,announce:@say_automatically)
      close=Button.new(_('Close'))
      save=Button.new(_('Save battle replay')) if @recording
      form=GameRoomUI::Form.new([summary,close,save].compact,program:@program,quiet:true)
      form.close_unless(&@valid)
      form.accept_button=form.cancel_button=close
      close.on(:press) { form.resume }
      save&.on(:press) { @program.save_audio_history(self) }
      form.wait
    end

    def stage_title(id)
      stage=id==:outpost ? Campaign::OUTPOST : Campaign::STAGES.fetch(id)
      stage.name
    end
  end
end
