# frozen_string_literal: true
require 'digest'
require_relative 'table_battle'
require_relative 'table_handoff'
require_relative 'playfield'
require_relative 'spectator_field'
require_relative 'results'
require_relative 'result_readout'
require_relative 'defeat_dialog'
require_relative 'field_recording'
require_relative '../game_room_ui'
require_relative '../realtime/progress'

module GameRoomPowerEmpires
  # One client per real table/session. The map lives in the ordinary game
  # field; refreshing chat, help or the roster must not replace the army.
  class Client
    using GameRoomLocalization::Translations
    # Seconds between spoken progress while a new host replays the battle.
    RESTORING_INTERVAL=8
    attr_reader :battle,:recording
    def initialize(program,game,clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },channel_factory:nil)
      @program,@game,@clock,@channel_factory=program,game,clock,channel_factory
      @presentation=PresentationSettings.new(program)
      @boot=Random.urandom(8).unpack1('H*')
      # Mixed into the board seed. The boot token is public, and a seed
      # derived from it alone lets any client recompute enemy starts.
      @seed_secret=Random.urandom(16).unpack1('H*')
      @fates={}; @local_history=[]; @local_history_revision=0
    end
    def bind_screen(session_id:,table_id:,owner:,viewer:,members:)
      @match=Digest::SHA256.hexdigest("GameRoom:power_empires:#{table_id}:#{session_id}")[0,24]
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
          announce_restoring unless bg
        elsif !@frozen
          @battle&.frame(background:bg)
          remember_participant_fates
          warn_about_full_journal unless bg
        end
        @control.announce_once if !bg && @end_status && @control.is_a?(ResultReadout)
      end
      true
    end
    def update_table_control(session)
      @owner=session['__table_owner'] if session['__table_owner'].is_a?(String) && !session['__table_owner'].empty?
      frozen=session['__frozen']==true
      @battle.table_paused=frozen if @battle && frozen != !!@frozen
      @frozen=frozen
    end
    def context_data; {'power_empires_boot'=>@boot,'power_empires_result'=>@result,'power_empires_referee'=>@receipt}; end
    def before_wait(replay,_viewer)
      return if @closed
      if replay.finished? || replay.state[:interrupted]
        return if @ended
        @ended=true
        @result_text=@game&.result_text(replay)
        @economic_defeat=true if @player_number && Array(replay.state[:economic_defeats]).include?(@player_number)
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
          @held=nil
        elsif @held && @owner.casecmp?(@viewer)
          restored=@held.reclaim(confirmed_owner:@owner)
          @held=nil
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
          speed:config.fetch(:speed),
          authority:authority,bank:bank,channel:channel,make_field:method(:make_field),on_field:method(:install_field),
          on_spectator:-> { @control=readout(_('Waiting for the next battle. Map viewing is disabled at this table.')); @refresh=true },
          on_result:->(_side){ capture_result },publish_result:->(side){ w=@battle.authority.world; @result=JSON.generate([side.to_s,(0...w.seats).map { |i| w.summary(i)[:score] },w.victory_surrenders,w.economic_defeats]) })
        @battle.table_paused=!!@frozen if @frozen || restored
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
        reason=economic_loss_text if @economic_defeat
        result=@end_status==:interrupted ? _('The battle was interrupted. No winner was declared.') : [@result_text || _('Game over.'),@report].compact.join("\n")
        text=[reason,result].compact.join("\n")
        spec.control=@control ||= ResultReadout.new(_('Battle map'),
          text:text,spoken_text:(@loss_presented ? result : text if reason),
          announce:->(line){ speak(line,stop:false,break_sequence:false) })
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
      @view_form=form
    end
    def detach_view; @progress&.detach; end
    def economic_loss_text
      _('No way to fight or rebuild. You lose this match.')
    end
    def tick
      @progress&.update
      return unless @defeat_pending && !@defeat_dialog && @view_form && !@closed && !@end_status && !@battle_over
      return unless @battle&.field
      @defeat_pending=false
      showing_here=true
      choice=DefeatDialog.show(program:@program,progress:@progress,parent:@view_form,
        cause_first:@economic_defeat,
        text:@economic_defeat ? economic_loss_text : @battle.field.defeat_text,
        announce:->(line) { @loss_presented=true; speak(line,stop:false,break_sequence:false) }) { |form| @defeat_dialog=form }
      return if @closed || @end_status || @battle_over || !@battle
      target=choice==:watch ? @battle.field&.grid : @view_form.send(:power_empires_chat_field,@view_form.fields.compact)
      if target && @view_form.fields.include?(target)
        @view_form.index=@view_form.fields.index(target)
        @view_form.focus
      end
    ensure
      @defeat_dialog=nil if showing_here
    end
    def local_history_entries; @local_history.dup; end
    def chronological_local_history?; true; end
    def local_history_revision; @local_history_revision; end
    def refresh_due?; due=@refresh; @refresh=false; !!due; end
    def action(*); false; end
    def event(*); end
    # The persistent map readout owns result speech; the common presenter
    # retains canonical history without announcing the same result twice.
    def presents_game_result?(_replay); true; end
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
    def remember_participant_fates
      field=@battle&.field
      return unless field
      field.participant_fates.each_with_index do |fate,side|
        next unless fate && !@fates.key?(side)
        @fates[side]=fate
        name=GameRoomParticipants.display_name(@participants.fetch(side))
        @local_history << (fate==:surrender ? _('%{player} capitulates.') : _('%{player} defeated.')) % {player:name}
        @local_history_revision+=1
      end
      if field.eliminated? && !@defeat_seen
        @economic_defeat=field.respond_to?(:economic_defeat?) && field.economic_defeat?
        @defeat_seen=true
        @defeat_pending=true
      end
    end
    def battle_config(replay)
      options=replay.state.fetch(:options)
      bots={}
      replay.players.each_with_index { |who,i| bots[i]=@game.bot_difficulty(options,who).to_sym if GameRoomParticipants.bot?(who) }
      {match_id:@match,layout:options.fetch('map').to_sym,accounts:replay.players,bots:bots,
       teams:@game.team_assignment(options,players:replay.players)&.seats,spectators:options['spectator_view']==true,
       speed:options.fetch('speed',1),time_pressure:options.fetch('time_pressure',0),
       seed:Digest::SHA256.hexdigest(@match+replay.state[:boot]+@seed_secret)[0,8].to_i(16)&0x7fff_ffff}
    end
    def channel_for(lane,owner,members)
      args={program:@program,match:lane,owner:owner,viewer:@viewer,clock:@clock,members:members}
      @channel_factory ? @channel_factory.call(**args) : GameRoomRealtime::EventChannel.new(**args)
    end
    def begin_handoff(replay,previous,generation)
      # Until the successor's receipt is public, this is the only confirmed
      # battle. It survives further changes of the table owner.
      @held=confirmed_battle(replay,previous,generation)
      @restoring_said=nil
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
        source:@held,config:battle_config(replay),clock:@clock)
    end
    def confirmed_battle(replay,previous,generation)
      return unless @viewer.casecmp?(previous)
      if @playing_generation==generation
        @battle&.authority || @held
      elsif generation==@boot && @handoff&.digest && @handoff.digest[0,32]==replay.state[:receipt]
        # Our receipt became public, but the restored battle has not opened.
        @playing_generation=generation
        @handoff.authority
      end
    end
    def announce_restoring
      percent=@handoff.restore_percent
      return unless percent
      now=@clock.call
      @restoring_said ||= now
      return if now-@restoring_said<RESTORING_INTERVAL
      @restoring_said=now
      speak(_('Restoring the battle: %{percent}%%.') % {percent:percent},stop:false,break_sequence:false)
    end
    def warn_about_full_journal
      return if @journal_warned || !@battle&.authority || @battle.authority.transferable?
      @journal_warned=true
      speak(_('This battle is too long to be handed over. If you leave the table, it will be interrupted.'),stop:false,break_sequence:false)
    end
    def close_handoff
      @handoff&.close
      @handoff=@handoff_from=@handoff_to=@receipt=nil
    end
    def capture_result(finish:false)
      # The last elimination can precede the public result by several frames.
      # There is no longer a battle to watch, even with the dialog open.
      @battle_over=true
      @defeat_dialog&.resume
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
      seat.enable_participant_observation if seat.respond_to?(:enable_participant_observation)
      field=seat.respond_to?(:spectating?) && seat.spectating? ? SpectatorField : Playfield
      field.new(seat,announce:->(line){ @recording&.field('voice','text'=>line); speak(line) },
        announce_automatically:->(line){ @recording&.field('voice','text'=>line); speak(line,stop:false,break_sequence:false) },
        choose:->(title,labels){ GameRoomUI.choose_index(title,labels,program:@program,index:0) },
        objective:-> { _('Defeat the other armies and destroy their settlements.') },
        confirm:->(line){ confirm(line.dup) },soundscape:mix,skirmish:true,persistent_defeat:true,presentation:@presentation,program:@program,
        participant_name:->(side){ name=@participants&.[](side) if side.is_a?(Integer) && side>=0; GameRoomParticipants.display_name(name) if name })
    end
    def stop_battle
      @defeat_dialog&.resume
      @battle&.close
      @battle=@control=nil
    end
  end
end
