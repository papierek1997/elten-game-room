# frozen_string_literal: true
require_relative '../../../games/catalog'
require_relative '../../../lib/game_event_protocol'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

game=GameRoomGames::CATALOG.build('power_empires')
repo=Object.new
def repo.players_for(session); session.fetch('__players'); end
def repo.actor_of(event,_session); event.fetch('__insertion_user'); end
def repo.event_id(event); event.fetch('id'); end
started={'id'=>1,'action'=>'power_empires_begin','value'=>'0123456789abcdef',
  '__insertion_user'=>'Alice','__authority_user'=>'Alice'}
observed=[[17,1,17,22,3,12,0,0],[33,4,28,38,6,57,27,0],
  [6,3,4,11,5,44,0,0],[32,5,27,10,0,66,27,0]]

[4,16].each do |count|
  players=['Alice']+(1...count).map { |i| "Player#{i}" }
  session={'__players'=>players,'__insertion_user'=>'Alice','__table_owner'=>'Alice',
    'options'=>JSON.generate(game.default_options)}
  before=game.replay(session,[started],repo)
  scores=count==4 ? observed : Array.new(count) { |i| Array.new(8) { |j| 2**53-1-i*8-j } }
  reason=count==4 ? [] : (0...count-1).to_a
  data=[(count-1).to_s,scores,reason]
  data<<[0,2] if count==4
  value=JSON.generate(data)
  assert(value.length>64)
  context=GameRoomGames::ActionContext.new(table_owner:'Alice',local_data:{'power_empires_result'=>value})
  selection=game.automatic_action(before,'Alice',context:context)
  status,plan=game.action_for(selection,before,'Alice',context:context)
  assert_equal(:ok,status)
  # This is the exact protocol boundary that rejected the observed match.
  GameRoomEventProtocol.validate_commands!(plan.events)
  assert(plan.events.length>1)
  events=plan.events.each_with_index.map do |event,i|
    {'id'=>i+2,'action'=>event.action,'value'=>event.value,
      '__insertion_user'=>'Alice','__authority_user'=>'Alice'}
  end
  events.size.times do |length|
    partial=game.replay(session,[started]+events.first(length),repo)
    assert(!partial.finished?,'Incomplete result declared a winner')
    assert_equal(1,partial.accepted_events.size)
  end
  final=game.replay(session,[started]+events,repo)
  assert(final.finished?)
  assert_equal(players.last,final.winner)
  assert_equal(scores,final.state[:scores])
  assert_equal(reason,final.state[:capitulations])
  assert_equal(data[3],final.state[:economic_defeats])
  assert_equal([started]+events,final.accepted_events)
  assert_equal(final.accepted_events,game.replay(session,[started]+events+events,repo).accepted_events)
  assert_equal(nil,game.automatic_action(final,'Alice',context:context))
  changed=session.merge('__table_owner'=>players[1])
  handoff={'id'=>100,'action'=>'power_empires_referee','value'=>started['value']+'f'*16+'b'*32,
    '__insertion_user'=>players[1],'__authority_user'=>players[1]}
  assert(!game.replay(changed,[started,handoff]+events,repo).finished?,'Old referee ended a transferred battle')
  transferred=events.map { |e| e.merge('__insertion_user'=>players[1],'__authority_user'=>players[1]) }
  assert_equal(players.last,game.replay(changed,[started,handoff]+transferred,repo).winner)
  # Corruption, gaps and mixed authors/authority cannot produce a result.
  broken=events.map(&:dup)
  broken[0]['value']=broken[0]['value'].sub(/.$/,'!')
  assert(!game.replay(session,[started]+broken,repo).finished?)
  assert(!game.replay(session,[started]+events.drop(1),repo).finished?)
  [:author,:authority].each do |kind|
    forged=events.map(&:dup)
    forged[1][kind==:author ? '__insertion_user' : '__authority_user']='Mallory'
    assert(!game.replay(session,[started]+forged,repo).finished?)
  end
end
puts 'Power Empires result transport: observed four-player finish, 16-player scores, protocol limits, partial/corrupt/forged fragments and duplicate finish passed.'
