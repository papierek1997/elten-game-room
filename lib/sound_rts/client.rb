# frozen_string_literal: true
require 'digest'
require_relative 'table_battle'
require_relative 'table_handoff'
require_relative 'playfield'
require_relative 'spectator_field'
require_relative 'results'
require_relative 'field_recording'
require_relative '../game_room_ui'
require_relative '../realtime/progress'

module GameRoomRTS
  # One client per real table/session. The map lives in the ordinary game
  # field; refreshing chat, help or the roster must not replace the army.
  class Client
    using GameRoomLocalization::Translations
    attr_reader :battle,:recording
    def initialize(program,game,clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },channel_factory:nil)
      @program,@game,@clock,@channel_factory=program,game,clock,channel_factory
      @presentation=PresentationSettings.new(program)
      @boot=Random.urandom(8).unpack1('H*')
    end
    def bind_screen(session_id:,table_id:,owner:,viewer:,members:)
      @match=Digest::SHA256.hexdigest("GameRoom:sound_rts:#{table_id}:#{session_id}")[0,24]
      @owner,@viewer,@members=owner.to_s,viewer.to_s,members
    end
    def start
      @progress=GameRoomRealtime::Progress.new(program:@program,clock:@clock,key:[@match,@viewer]) do |bg|
        if @handoff
          @handoff.frame
          if @owner.casecmp?(@viewer)
            if @handoff.digest
              @receipt ||= @handoff_from+@boot+@handoff.digest[0,32]
            elsif @handoff.failed
              @result='interrupted'
            end
          end
        elsif !@frozen
          @battle&.frame(background:bg)
        end
      end
      true
    end
    def update_table_control(session)
      @owner=session['__table_owner'] if session['__table_owner'].is_a?(String) && !session['__table_owner'].empty?
      @battle&.silence if !@frozen && session['__frozen']==true
      @frozen=session['__frozen']==true
    end
    def context_data; {'rts_boot'=>@boot,'rts_result'=>@result,'rts_referee'=>@receipt}; end
    def before_wait(replay,_viewer)
      return if @closed
      if replay.finished? || replay.state[:interrupted]
        return if @ended
        @ended=true
        @result_text=@game&.result_text(replay)
        close_handoff
        if (scores=replay.state[:scores])
          @report=replay.players.zip(scores).map { |name,row| "#{GameRoomParticipants.display_name(name)}: #{Results.text(row)}" }.join("\n")
        end
        capture_result(finish:true) unless replay.state[:interrupted]
        stop_battle
        @end_status=replay.state[:interrupted] ? :interrupted : :finished
        @refresh=true
        return
      end
      token=replay.state[:boot]
      return unless token
      generation=replay.state.fetch(:generation)
      referee=replay.state.fetch(:referee)
      if !@owner.casecmp?(referee)
        begin_handoff(replay,referee,generation) unless @handoff_to==[@owner.downcase,generation]
        return
      end
      restored=nil
      if @handoff_to
        if @handoff_from!=generation
          @handoff&.committed(referee,replay.state[:receipt])
          restored=@handoff.authority if @handoff && @owner.casecmp?(@viewer) && generation==@boot &&
            @handoff.digest && @handoff.digest[0,32]==replay.state[:receipt]
          @last_successor=referee.downcase
        end
        close_handoff
      end
      return if @battle && @playing_generation==generation
      # A process that lost its private world cannot restart at tick zero,
      # including after an ownership change has already been recorded.
      if @owner.casecmp?(@viewer) && (generation!=@boot || (!restored && (generation!=token || @ever_started)))
        stop_battle
        @result='interrupted'
        return
      end
      stop_battle if @battle
      @player_number=replay.players.index { |p| p.casecmp?(@viewer) }
      @participants=replay.players.dup
      config=battle_config(replay)
      lane=Digest::SHA256.hexdigest(@match+generation)[0,24]
      bank=Bank.new(@program)
      unless @recording_attempted
        @recording_attempted=true
        @recording=FieldRecording.start(@program,@game,replay.players,@viewer,!restored && !@ever_started,@clock)
      end
      bank.recorder=@recording
      channel=channel_for(lane,@owner,@members)
      begin
        authority=restored || (HostedMatch.new(**config,owner:@viewer) if @owner.casecmp?(@viewer))
        @battle=TableBattle.new(program:@program,match_key:lane,owner:@owner,viewer:@viewer,accounts:replay.players,
          layout:config[:layout],seed:config[:seed],teams:config[:teams],bots:config[:bots],spectators:config[:spectators],clock:@clock,members:@members,
          speed:replay.state.fetch(:options).fetch('speed',1),
          authority:authority,bank:bank,channel:channel,make_field:method(:make_field),on_field:method(:install_field),
          on_spectator:-> { @control=readout(_('Waiting for the next battle. Map viewing is disabled at this table.')); @refresh=true },
          on_result:->(_side){ capture_result },publish_result:->(side){ w=@battle.authority.world; @result=JSON.generate([side.to_s,(0...w.seats).map { |i| w.summary(i)[:score] },w.victory_surrenders]) })
        @playing_generation=generation
        @ever_started=true if authority
      rescue StandardError
        bank.close
        channel&.close
        raise
      end
    end
    def bind_surface_spec(spec)
      return unless spec.is_a?(GameSurfaces::BattleMapSpec)
      if @end_status
        spec.control=@control ||= readout(@end_status==:interrupted ? _('The battle was interrupted. No winner was declared.') : [@result_text || _('Game over.'),@report].compact.join("\n"))
      else
        spec.control=@control || (@connecting ||= readout(_('Connecting to the battlefield.')))
      end
    end
    def background_progress?; true; end
    def progress_frame(background:true); @progress&.update(background:background); end
    def attach_view(form,_surface)
      return if @closed
      form.extend(MapTabRouting) unless form.is_a?(MapTabRouting)
      @progress&.attach(form)
    end
    def detach_view; @progress&.detach; end
    def tick; @progress&.update; end
    def refresh_due?; due=@refresh; @refresh=false; !!due; end
    def action(*); false; end
    def event(*); end
    def error(_status); end
    def automatic_error(_status); end
    def after_events(replay,viewer,context:); before_wait(replay,viewer); end
    def outgoing_referee?
      !!(@battle&.authority || (@handoff && @handoff_from && !@owner.casecmp?(@viewer)))
    end

    # An ordinary voluntary departure confirms table ownership FIRST, then
    # keeps its private endpoint alive until the successor has the image.
    # Cancelling this wait keeps the player at the table, not the old title.
    def await_successor(owner,replay)
      return true if @ended || (!outgoing_referee? && @last_successor==owner.downcase)
      update_table_control({'__table_owner'=>owner})
      before_wait(replay,@viewer)
      return true if @ended || @last_successor==owner.downcase && !@handoff_to
      cancel=Button.new(_('Cancel'))
      form=GameRoomUI::Form.new([readout(_('Updating table')),cancel],program:@program,quiet:true)
      form.cancel_button=cancel
      done=false
      cancel.on(:press) { form.resume }
      started=@clock.call
      form.add_timer(FormTimer.new(0.04,repeat:true) do
        progress_frame(background:true)
        stalled=@clock.call-(@handoff&.idle_since || started)>=TableHandoff::IDLE_TIMEOUT+5
        if @ended || @closed || @handoff&.acknowledged || (@last_successor==owner.downcase && !@handoff_to) || stalled
          done=true
          form.resume
        end
      end)
      form.wait
      done
    end
    def close
      return if @closed
      @closed=true
      @progress&.close
      close_handoff
      stop_battle
    end
    private
    def battle_config(replay)
      options=replay.state.fetch(:options)
      bots={}
      replay.players.each_with_index { |who,i| bots[i]=@game.bot_difficulty(options,who).to_sym if GameRoomParticipants.bot?(who) }
      {match_id:@match,layout:options.fetch('map').to_sym,accounts:replay.players,bots:bots,
       teams:@game.team_assignment(options,players:replay.players)&.seats,spectators:options['spectator_view']==true,
       seed:Digest::SHA256.hexdigest(@match+replay.state[:boot])[0,8].to_i(16)&0x7fff_ffff}
    end
    def channel_for(lane,owner,members)
      args={program:@program,match:lane,owner:owner,viewer:@viewer,clock:@clock,members:members}
      @channel_factory ? @channel_factory.call(**args) : GameRoomRealtime::EventChannel.new(**args)
    end
    def begin_handoff(replay,previous,generation)
      source=@battle&.authority if @playing_generation==generation && @viewer.casecmp?(previous)
      @personal_view=@battle.field.navigation if @battle&.field
      close_handoff
      stop_battle
      @result=nil
      @refresh=true
      @handoff_from=generation
      @last_successor=nil
      @handoff_to=[@owner.downcase,generation]
      return unless @viewer.casecmp?(previous) || @viewer.casecmp?(@owner)
      # A return to the original host is a new term as well, not a revival
      # of the generation used before the first handoff.
      @boot=Random.urandom(8).unpack1('H*') if @viewer.casecmp?(@owner)
      key=TableHandoff.key(@match,generation,@owner)
      # The relay invitation only addresses these two accounts; never expose
      # a new referee's complete journal to other players or observers.
      names=[previous,@owner].freeze
      channel=channel_for(key,@owner,->{names})
      @handoff=TableHandoff.new(channel:channel,key:key,previous:previous,owner:@owner,viewer:@viewer,
        source:source,config:battle_config(replay),clock:@clock)
    end
    def close_handoff
      @handoff&.close
      @handoff=@handoff_from=@handoff_to=@receipt=nil
    end
    def capture_result(finish:false)
      seat=@battle&.guest&.seat
      values=if seat
        seat.summary&.[](:score)
      elsif (host=@battle&.authority) && (index=@player_number)
        host.world.summary(index)[:score]
      end
      @report ||= Results.text(values)
      return unless finish
      unless @field_finished
        @recording&.field('voice','text'=>@report) if @report
        @recording&.field('end')
      end
      @field_finished=true
    end
    def install_field(field)
      field.resume_navigation(@personal_view) if @personal_view
      @personal_view=nil
      @control=field.grid
      @refresh=true
    end
    def readout(text)
      EditBox.new(_('Battle map'),type:EditBox::Flags::ReadOnly,text:text,quiet:true)
    end
    def make_field(seat,mix)
      field=seat.respond_to?(:spectating?) && seat.spectating? ? SpectatorField : Playfield
      field.new(seat,announce:->(line){ @recording&.field('voice','text'=>line); speak(line) },
        choose:->(title,labels){ GameRoomUI.choose_index(title,labels,program:@program,index:0) },
        objective:-> { _('Defeat the other armies and destroy their settlements.') },
        confirm:->(line){ confirm(line.dup) },soundscape:mix,skirmish:true,presentation:@presentation,program:@program,
        participant_name:->(side){ name=@participants&.[](side) if side.is_a?(Integer) && side>=0; GameRoomParticipants.display_name(name) if name })
    end
    def stop_battle
      @battle&.close
      @battle=@control=nil
    end
  end
end
