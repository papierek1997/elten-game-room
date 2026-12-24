# frozen_string_literal: true
require 'json'
require_relative '../../../games/catalog'
require_relative '../../../lib/power_empires/cues'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

root=File.expand_path('../../..',__dir__)
manifest=JSON.parse(File.read(File.join(root,'manifest.json')))
sounds=manifest.fetch('required_assets').fetch('sounds')
expected=GameRoomPowerEmpires::Cues::ALL_IDS.map { |id| GameRoomPowerEmpires::Cues.name(id) }
assert_equal(expected.sort,sounds.grep(/\Apower_empires_/).sort)
assert_equal(expected.sort,Dir.glob('power_empires_*.opus',base:File.join(root,'Audio')).map { |p| File.basename(p,'.opus') }.sort)
assert(expected.all? { |id| File.binread(File.join(root,'Audio',id+'.opus'),4)=='OggS' })
game=GameRoomGames::CATALOG.build('power_empires')
assert_equal('Power Empires',game.name)
assert(!GameRoomGames::CATALOG.tournament_ids.include?(game.id))
assert_equal(6,game.option_definitions.size)
assert_equal(0,game.normalize_options({'time_pressure'=>7})['time_pressure'])
assert_equal(15,game.normalize_options({'time_pressure'=>15})['time_pressure'])
assert_equal(false,game.default_options['spectator_view'])
assert_equal(true,game.normalize_options({'spectator_view'=>true})['spectator_view'])
assert_equal(false,game.normalize_options({'spectator_view'=>'yes'})['spectator_view'])
assert(game.option_definitions.none? { |d| d.key=='difficulty' })
assert_equal(1,game.default_options['speed'])
assert_equal('easy',game.default_options['difficulty'])
speed=game.option_definitions.find { |o| o.key=='speed' }
assert_equal([0.5,1,2,4],speed.choices.map(&:first))
speed.choices.each do |choice|
  rate,label=choice.value,choice.label
  options=game.normalize_options({'speed'=>rate})
  assert_equal(rate,options['speed'])
  assert(game.notification_variant(options).include?(label))
end
assert_equal(8,game.maximum_players)
wide=game.default_options.merge('map'=>'js13')
assert_equal(nil,game.validation_error(wide,player_count:8))
assert_equal('This map is for 4 to 8 players.',game.validation_error(wide,player_count:9))
map_label=game.option_definitions.find { |o| o.key=='map' }.choices.find { |c| c.value=='js13' }.label
assert(map_label.end_with?('(4–8)'),"The table offered more seats than the service: #{map_label}")
assert_equal(nil,game.validation_error(game.default_options,player_count:8))
assert(game.validation_error(game.default_options.merge('team_size'=>2),player_count:3))
repo=Object.new
def repo.players_for(s); s.fetch('__players'); end
def repo.event_id(e); e.fetch('id'); end
def repo.actor_of(e,_); e.fetch('actor'); end
seats=%w[Alice Bob Chris Dana]
opts=game.with_team_assignment(game.default_options.merge('team_size'=>2),players:seats,seats:[0,1,0,1])
s={'__players'=>seats,'__insertion_user'=>'Ref','__table_owner'=>'Ref','options'=>JSON.generate(opts)}
ctx=GameRoomGames::ActionContext.new(table_owner:'Ref',local_data:{'power_empires_boot'=>'0123456789abcdef'})
events=[]
send_action=->(actor,n) do
  view=game.replay(s,events,repo)
  act=game.automatic_action(view,actor,context:ctx)
  assert(act)
  status,plan=game.action_for(act,view,seats.first,context:ctx)
  assert_equal(:ok,status)
  ev=plan.events.first
  events<<{'id'=>n,'__insertion_user'=>actor,'__authority_user'=>'Ref','actor'=>seats.first,'action'=>ev.action,'value'=>ev.value}
end
send_action.call('Ref',1)
assert_equal(nil,game.automatic_action(game.replay(s,events,repo),'Bob',context:ctx))
ctx.local_data={'power_empires_result'=>'1'}
bogus={'id'=>2,'__insertion_user'=>'Bob','__authority_user'=>'Ref','action'=>'power_empires_result','value'=>'0'}
assert(!game.replay(s,events+[bogus],repo).finished?)
send_action.call('Ref',3)
out=game.replay(s,events+[events.last],repo)
scores=Array.new(4) { [0]*8 }
with_reason=game.replay(s,[events.first,events.last.merge('value'=>JSON.generate(['1',scores,[0]]))],repo)
assert(game.result_text(with_reason).include?('Reason for victory: Alice capitulated.'))
forged_reason=game.replay(s,[events.first,events.last.merge('value'=>JSON.generate(['1',scores,[99]]))],repo)
assert(!forged_reason.finished?,'Malformed surrender cause was accepted')
assert_equal(2,out.accepted_events.size)
assert(out.finished? && !out.draw)
assert_equal('Game winners: Bob, Dana.',game.result_text(out))
solo=game.replay(s.merge('options'=>JSON.generate(game.default_options)),events,repo)
assert_equal('Bob won the game.',game.result_text(solo))
assert(!events.to_s.match?(/gold|units|worker|orders/))
lost=game.replay(s,[events.first,events.last.merge('value'=>'interrupted')],repo)
assert(!lost.finished? && !lost.draw && !lost.winner && game.result_text(lost).nil?)
assert_equal('power_empires_authority_lost',game.interruption_reason(lost))
assert_equal(nil,game.automatic_action(lost,'Ref',context:ctx))
first=events.first
old=first['value']
gen='fedcba9876543210'
receipt=old+gen+'ab'*16
changed=s.merge('__table_owner'=>'Bob')
ctx=GameRoomGames::ActionContext.new(table_owner:'Bob',local_data:{'power_empires_referee'=>receipt})
base=game.replay(changed,[first],repo)
assert_equal(receipt,game.automatic_action(base,'Bob',context:ctx)['value'])
handoff={'id'=>2,'__insertion_user'=>'Bob','__authority_user'=>'Bob','action'=>'power_empires_referee','value'=>receipt}
ending=handoff.merge('id'=>3,'action'=>'power_empires_result','value'=>'1')
assert(!game.replay(changed,[first,ending],repo).finished?)
assert_equal('Ref',game.replay(changed,[first,handoff.merge('value'=>gen+receipt[16..])],repo).state[:referee])
again=game.replay(changed,[first,handoff,handoff],repo)
assert_equal('Bob',again.state[:referee])
assert_equal(gen,again.state[:generation])
assert_equal(2,again.accepted_events.size)
assert_equal(false,game.replay(changed,[first,handoff,ending.merge('__insertion_user'=>'Ref')],repo).finished?)
assert_equal(3,game.replay(changed,[first,handoff,ending,ending],repo).accepted_events.size)
%w[en pl cs es ru].each do |language|
  GameRoomLocalization.boot(directory:File.join(root,'locale'),settings:{'interface_language'=>language})
  book=game.rule_book
  assert_equal('controls',book.sections.last.id.to_s)
  rows=book.documents.find { |entry| entry.id==:controls }.paragraphs
  # Global Ctrl+F1 remains in shared contextual help; the game reference owns
  # its actual map actions and the new game-specific computer setting.
  ['W / Shift+W:', 'E / Shift+E:', 'A / Shift+A:', 'Shift+Enter:', 'Ctrl+Shift+D:',
    'Alt+M:', 'Alt+F3:', 'F11:', 'Alt+F11:'].each do |key|
    assert(rows.any? { |r| r.start_with?(key) }, "#{language}: missing #{key} from lobby rules")
  end
  assert(rows.none? { |r| r.start_with?('F1 / Shift+F1 / F2:', 'F3:', 'F4:', 'F7:') },"#{language}: table or host keys still advertised as game commands")
  settings=book.sections.find { |section| section.id==:settings }
  assert(settings.paragraphs.any? { |r| r.include?('F7') && r.include?('Alt+M') },"#{language}: rules omit how to open chat and return to the battle map")
  assert(book.documents.find { |entry| entry.id==:rules }.text.include?('Ctrl+F1'),"#{language}: rules omit the shared help entry point")
  assert(book.sections.any? { |section| section.id.to_s=='economy' })
  assert(!game.short_description.empty?)
end
puts 'Power Empires is in the ordinary catalog: options, teams, start, per-epoch result, rules and all shipped recordings verified.'
