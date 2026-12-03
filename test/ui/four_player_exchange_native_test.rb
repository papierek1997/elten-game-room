require_relative '../support/duck_challenge_native'
require_relative '../../games/three_five_eight'
require 'json'
class FourNativeRepository
  def players_for(_session); %w[A B C D]; end
  def actor_of(event,_session=nil); event.fetch('actor'); end
  def event_id(event); event.fetch('id'); end
end
GameRoomLocalization.boot(settings:{'interface_language'=>'pl'},host_language:'pl')
game=GameRoomGames::ThreeFiveEight.new
repository=FourNativeRepository.new
session={'options'=>JSON.generate(game.normalize_options('variant'=>'four'))}
events=[]
replay=game.replay(session,events,repository)
phases=[]
2.times do |round|
  dealer=round
  events << {'id'=>events.size+1,'actor'=>'A','action'=>'deal','value'=>"#{round+1}|#{dealer}|#{(round+1).to_s(16).rjust(32,'0')}"}
  replay=game.replay(session,events,repository)
  150.times do
    break if replay.state[:phase]==:round_complete
    actor=replay.current_player
    phase=replay.state[:phase]
    phases << phase
    driver=DuckChallengeNativeDriver.new
    surface=GameSurfaces.build(game.surface_spec(replay,actor))
    form=driver.form(surface)
    actions=[]
    surface.on_action { |action| actions << action.to_h }
    driver.frame(form)
    if phase==:choosing_contract
      driver.frame(form,driver.tap(0x09))
    else
      legal=game.legal_actions(replay,actor)
      cards=surface.displayed_hand_cards('hand')
      index=cards.index { |card| legal.any? { |choice| choice['card_id']==card.id } }
      assert(index,'no selectable legal card')
      index.times do
        driver.frame(form)
        driver.frame(form,driver.tap(0x28))
      end
    end
    driver.frame(form)
    driver.frame(form,driver.tap(0x0d))
    if phase==:exchanging
      assert(actions.empty?,'exchange skipped its recipient choice')
      driver.frame(form)
      driver.frame(form,driver.tap(0x0d))
    end
    assert(actions.size==1,"#{phase}: native action missing or duplicated")
    status,plan=game.action_for(actions.first,replay,actor)
    assert(status==:ok,"#{phase}: native action rejected: #{actions.first.inspect}")
    command=plan.events.first
    events << {'id'=>events.size+1,'actor'=>actor,'action'=>command.action,'value'=>command.value}
    replay=game.replay(session,events,repository)
    assert(replay.accepted_events.size==events.size,'native move refused by replay')
  end
  assert(replay.state[:phase]==:round_complete,'native deal failed to finish')
end
assert((%i[choosing_contract exchanging exchange_return playing]-phases).empty?,'a four-player UI phase was not exercised')
puts 'PASS four-player native contract selection, recipient choices, ranked returns, legal plays, two complete deals'
