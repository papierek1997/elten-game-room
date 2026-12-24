# frozen_string_literal: true
require_relative '../game_room_localization'
require_relative '../realtime/progress'

module GameRoomPowerEmpires
  module EditorTestRun
    using GameRoomLocalization::Translations
    private
    def test_objective(world)
      return _('Reach %{place}.') % {place:@project.coordinate(@project.data['goal'])} if @project.mission?
      points=world.available_claims.map do |s,number,mode,value,progress,required|
        unless mode
          next _('%{place}. First to enter gains neutral army %{number}.') % {place:@project.coordinate(s),number:number}
        end
        owner=1-number
        parts=[owner_label(owner),claim_condition(owner,s,mode,value)]
        if required
          parts << (_('Progress: %{count} of %{total}') % {count:progress,total:required})
        end
        parts.join('. ')
      end
      points.empty? ? _('Skirmish') : [_('Skirmish'),points.join(' ')].join('. ')
    end

    def test_project
      d=@project.data
      count=@project.players.size
      unless @project.mission?
        v=ask([[_('Players including bots'),count,d['minimum']..count],
               [_('Bot difficulty'),0,[_('Easy'),_('Normal'),_('Hard')]]],_('Test map'))
        return unless v
        count,level=v
      end
      return unless check_project(count,testing:true)
      @notice=nil
      world=@project.preview(count:count,speed:@speed)
      slots=Commander.planning_slots((1...count).to_a,1)
      opponents=(1...count).map do |n|
        Commander.new(Seat.new(world,n),difficulty:%i[easy normal hard][level],seed:n+1,slot:slots[n])
      end
      bank=Bank.new(@program)
      mix=Soundscape.new(bank,world.map.width)
      field=Playfield.new(Seat.new(world,0),announce:->(s){ speak(s) },
        announce_automatically:->(s){ speak(s,stop:false,break_sequence:false) },
        choose:->(title,labels){ choose(title,labels) },objective:-> { test_objective(world) },confirm:->(s){ confirm(s.dup) },
        soundscape:mix,presentation:PresentationSettings.new(@program),program:@program)
      back=Button.new(_('Return to map design'))
      form=GameRoomUI::Form.new([field.grid,back],program:@program,quiet:true)
      form.extend(MapTabRouting)
      form.close_unless(&@valid)
      form.cancel_button=back
      back.on(:press) { form.resume }
      battle=Battle.new(world,advance:-> { opponents.each(&:update);world.step },speed:@speed,finished:->(_side){ form.resume })
      battle.listen(0,field:field,mix:mix)
      progress=GameRoomRealtime::Progress.new(program:@program,key:[:power_empires_editor,object_id],
        clock:-> {Process.clock_gettime(Process::CLOCK_MONOTONIC)}) do |bg|
        next unless @valid.call
        bank.warm(2)
        battle.frame(background:bg)
      end
      progress.attach(form)
      form.wait
      @notice=world.outcome.nil? ? _('Return to map design') :
        (world.outcome==world.team_for(0) ? _('Victory') : (world.outcome==:draw ? _('Draw') : _('Defeat')))
    ensure
      progress&.close
      battle&.close
      bank&.close
    end
  end
end
