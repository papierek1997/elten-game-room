require_relative '../support/duck_challenge_native'
require_relative '../../games/three_five_eight'
require 'json'

class MizerkaNativeRepository
  def players_for(_session); %w[Alice Bob Carol]; end
  def actor_of(event,_session=nil); event.fetch('actor'); end
  def event_id(event); event.fetch('id'); end
end

%w[en pl cs es ru].product(%w[H MISERE]).each do |language,contract|
  GameRoomLocalization.boot(settings:{'interface_language'=>language},host_language:language)
  game=GameRoomGames::ThreeFiveEight.new
  repository=MizerkaNativeRepository.new
  session={'options'=>JSON.generate(game.normalize_options('variant'=>'mizerka'))}
  events=[{'id'=>1,'actor'=>'Alice','action'=>'deal','value'=>"1|0|#{'0'*32}"},
    {'id'=>2,'actor'=>'Bob','action'=>'choose_contract','value'=>contract}]
  replay=game.replay(session,events,repository)
  %w[Bob Carol Alice].zip([7,5,1]).each do |actor,count|
    assert(replay.state[:phase]==:quota_discard && replay.current_player==actor,'wrong talon exchange turn')
    original=replay.state[:hands][actor].dup
    assert(replay.state[:quota_stock_count] == 13 - [7,5,1].take(%w[Bob Carol Alice].index(actor)).sum, 'wrong remaining stock')
    count.times do |index|
      driver=DuckChallengeNativeDriver.new
      surface=GameSurfaces.build(game.surface_spec(replay,actor))
      form=driver.form(surface)
      emitted=[]
      surface.on_action { |action| emitted << action.to_h }
      driver.frame(form)
      driver.frame(form,driver.tap(0x0d))
      assert(emitted.size==1,'native Enter did not select exactly one card')
      selection=emitted.first
      before=Marshal.dump(replay.state)
      assert(game.action_for(selection,replay,'observer').first!=:ok,'observer can discard')
      assert(Marshal.dump(replay.state)==before,'refusal mutated the hand')
      status,plan=game.action_for(selection,replay,actor)
      assert(status==:ok,"#{language}: native Enter action rejected: #{selection.inspect}")
      command=plan.events.first
      events << {'id'=>events.size+1,'actor'=>actor,'action'=>command.action,'value'=>command.value}
      replay=game.replay(session,events,repository)
      assert(replay.state[:hands][actor].size==12-index,'discard failed or drew a replacement too early')
      assert((replay.state[:hands][actor]-original).empty?,'replacement leaked before confirmation')
      assert(game.describe_event(events.last,repository,replay,actor).size == 2, 'discard did not announce remaining allowance')
      refreshed=GameSurfaces.reconcile(game.surface_spec(replay,actor),previous:surface,state:surface.state)
      assert(refreshed.fields.first.equal?(surface.fields.first),'discard unnecessarily replaced the native hand control')
      current=refreshed.displayed_hand_cards('hand')[refreshed.fields.first.index]
      assert(current && replay.state[:hands][actor].include?(current.id),'refresh retained the discarded card cursor')
    end
    driver=DuckChallengeNativeDriver.new
    surface=GameSurfaces.build(game.surface_spec(replay,actor))
    form=driver.form(surface)
    emitted=[]
    surface.on_action { |action| emitted << action.to_h }
    driver.frame(form)
    driver.frame(form,driver.tap(0x09))
    assert(form.index==surface.fields.size-1,'Tab did not reach the draw button')
    driver.frame(form)
    driver.frame(form,driver.tap(0x0d))
    assert(emitted.size==1 && emitted.first['action']=='quota_draw',"native draw button did not confirm the whole packet: #{emitted.inspect}; focus #{form.index}; fields #{form.fields.map(&:class)}")
    status,plan=game.action_for(emitted.first,replay,actor)
    assert(status==:ok,'draw confirmation rejected')
    command=plan.events.first
    events << {'id'=>events.size+1,'actor'=>actor,'action'=>command.action,'value'=>command.value}
    replay=game.replay(session,events,repository)
    assert(replay.state[:hands][actor].size==13,'batch draw did not restore thirteen cards')
    assert(replay.state[:quota_previous_exchange]==[actor,count],'previous exchange count was lost')
    announcement=game.describe_event(events.last,repository,replay,actor)
    assert(announcement.any? { |text| text.include?(actor) && text.include?(count.to_s) },'exchange result missing from speech')
    if actor == 'Bob'
      expected = {'en'=>'Bob exchanged 7 cards.', 'pl'=>'Bob wymienia 7 kart.', 'cs'=>'Bob vyměnil 7 karet.',
        'es'=>'Bob ha cambiado 7 cartas.', 'ru'=>'Bob обменял 7 карт.'}.fetch(language)
      assert(announcement.include?(expected),"#{language}: missing compiled exchange translation: #{announcement.inspect}")
      assert(announcement.last.include?('6'),'next player was not told about the six remaining cards')
      heading = game.send(:hand_header,replay.state,'Carol')
      assert(heading.include?(expected) && heading.include?('6'),'hand heading lost previous and remaining counts')
    end
    assert(game.action_for(emitted.first,replay,actor).first!=:ok,'same player can draw twice')
  end
  assert(replay.state[:phase]==:playing && replay.state[:kitty].empty?,'full talon did not start play')
end
puts 'PASS native Enter -> discard reducer -> batch draw, three players, 7/5/1 replacements, all languages'
