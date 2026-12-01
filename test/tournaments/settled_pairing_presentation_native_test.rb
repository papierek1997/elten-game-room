require_relative '../support/tournament_control_callbacks'
require_relative '../support/tournament_entry_context'
require_relative '../../lib/tournaments/server_schedule_overview'
T=GameRoomTournaments
%w[en pl cs es ru].each do |language|
  GameRoomLocalization.boot(settings:{'interface_language'=>language,'known_languages'=>[language]})
  loc=->(msg){GameRoomContent.utf8(GameRoomLocalization.translate(msg))}
  unplayed=loc.call('Not played. No points were awarded for this pairing.')
  forfeit=loc.call('This match was decided by forfeit.')
  assert(language=='en' || (unplayed!='Not played. No points were awarded for this pairing.' && forfeit!='This match was decided by forfeit.'), 'Incomplete match translations')
  program=TournamentEntryContextTest::Program.new
  alerts=[]
  workspace=Struct.new(:actor).new('alpha')
  owner=T::Dialogs::Owner.new(-> {'alpha'},->(value){alerts<<value})
  matches=[[1,'a',%w[alpha beta]],[2,'a',%w[beta alpha]],[1,'b',%w[gamma delta]],[1,'c',%w[eta zeta]]].map do |leg,id,players|
    {'match_id'=>id,'leg'=>leg,'players'=>players}
  end
  # Here it is the second leg that has the organizer's decision: never
  # assume that every return fixture is unplayed, or that leg 1 was played.
  receipts=[matches[1].slice('match_id','leg').merge('kind'=>'ordinary-match-forfeit-v3','organizer'=>'alpha','summary'=>{'resolution'=>'all_zero'}),
    matches[2].slice('match_id','leg').merge('kind'=>'ordinary-match-result-v1','summary'=>{'winners'=>['gamma']}),
    matches[3].slice('match_id','leg').merge('kind'=>'ordinary-match-forfeit-v1','summary'=>{'winners'=>['eta']})]
  view={'results'=>receipts,'settled_without_play'=>[matches[0].slice('match_id','leg').merge('source'=>matches[1].slice('match_id','leg'))],'standings'=>[]}
  frozen_view=Marshal.dump(view)
  opts={'roster'=>matches.flat_map{|m|m['players']}.uniq,'format'=>'knockout','schedule_id'=>'s','matches'=>matches,'knockout'=>{'round'=>1}}
  program.define_singleton_method(:ordinary_tournament_overview){|*,**|{'candidate'=>opts,'storage'=>'confirmed','results'=>view}}
  program.define_singleton_method(:open_ordinary_tournament_match){|*|raise 'A resolved match was started'}
  screen=T::ServerScheduleOverview.new(program:program,workspace:workspace,owner:owner,
    publication:{'title'=>'Cup','__insertion_user'=>'organizer','publication_key'=>'cup'})
  driver=TournamentControlCallbacks.new
  driver.step(loc.call('Tournament matches')) do |form|
    list=form.fields.first
    details=form.fields.find{|f|f.respond_to?(:header) && f.header==loc.call('Information')}
    assert(!details.text.include?(loc.call('Choose a match and press Enter to play. Results are recorded automatically.')),
      'A player with no remaining fixture was told to play')
    assert(list.options[0].include?('4/4') && list.options[1].include?(unplayed) && !list.options[1].include?(loc.call('Forfeit')), 'The unplayed leg looks like a second forfeit')
    (1..4).each{|i|list.index=i;list.trigger(:select)}
    assert(alerts==[unplayed,loc.call('Administrative result. Organizer: %{organizer}.')%{organizer:'alpha'},
      loc.call('This match has already been played.'),forfeit], 'Enter confused a played fixture with an administrative result')
    list.index=1
    menu=Object.new;actions={}
    menu.define_singleton_method(:option){|label,*,&b|actions[label]=b}
    list.context(menu,false)
    assert(actions.keys==[loc.call('Result details')], 'Unplayed closed leg allows play')
    actions.values.first.call
  end
  driver.step(loc.call('Result details')) do |form|
    assert(form.fields.first.text==unplayed, 'Result details duplicated the other fixture’s award')
    form.cancel_button.press
  end
  driver.step(loc.call('Tournament matches')){|form|form.cancel_button.press}
  screen.run
  driver.finish
  assert(Marshal.dump(view)==frozen_view, 'Displaying a closed fixture added a result')
ensure
  program&.finalize
  program&.class&.app_runtime&.close
end
puts 'PASS knockout fixture, administrative result, forfeit and played notices in all five languages'
