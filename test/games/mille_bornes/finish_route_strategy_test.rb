require_relative '../../support/mille_bornes'
include MilleBornesTest

test('finite deck prefers an available finish over an unreachable extra distance') do
  fixture = Fixture.new(players:%w[Alice Bob], options:{'recycle_discard'=>false, 'counterflow'=>false})
  state = fixture.scenario
  state[:tracks][0].merge!(miles:775, moving:true, two_hundreds:0)
  state[:tracks][1].merge!(miles:225, moving:true, two_hundreds:0)
  state[:spent] = (1..10).map { |i| "25:#{i}" } + (1..6).map { |i| "100:#{i}" } + %w[75:1 75:2 go:1 go:2]
  state[:hands] = {'Alice'=>%w[200:1 100:7 75:3 50:1], 'Bob'=>%w[fuel:1 fuel:2 repairs:1 repairs:2]}
  deck = fixture.game.send(:deck_for, state[:options])
  state[:draw_pile], state[:discard] = deck - state[:spent] - state[:hands].values.flatten, []
  equal(deck.sort, (state[:spent]+state[:draw_pile]+state[:hands].values.flatten).sort, 'Conserved physical deck')
  replay = fixture.snapshot(state)
  before = Marshal.dump(state)
  action = fixture.game.bot_strategy.choose(actions:fixture.game.legal_actions(replay,'Alice'), actor:'Alice',
    game:fixture.game, replay:replay, random_source:GameRoomRandom::SeededSource.new(31))
  assert(action['action']=='play' && action['card']!='200:1', 'Do not strand at 975 with every 25 spent')
  equal(:ok, fixture.game.action_for(action,replay,'Alice',context:fixture.context).first, 'Normal validation')
  equal(before, Marshal.dump(state), 'No mutation while planning')
end

test('a discarded 25 is available only in a recycled deck') do
  [false,true].each do |recycle|
    fixture = Fixture.new(players:%w[Alice Bob], options:{'recycle_discard'=>recycle})
    game, state = fixture.game, fixture.scenario
    state[:tracks][0].merge!(miles:775, moving:true)
    state[:tracks][1].merge!(miles:225, moving:true)
    state[:spent] = (1..9).map { |i| "25:#{i}" } + (1..7).map { |i| "100:#{i}" } + %w[75:1 go:1 go:2]
    state[:hands] = {'Alice'=>%w[200:1 100:8 75:2 50:1], 'Bob'=>%w[fuel:1 fuel:2 repairs:1 repairs:2]}
    state[:discard] = ['25:10']
    state[:draw_pile] = game.send(:deck_for, state[:options]) - state[:spent] - state[:discard] - state[:hands].values.flatten
    view = fixture.snapshot(state)
    equal(recycle, game.send(:bot_finish_possible?, view, state[:tracks].first, '200'), 'Discard availability')
    next if recycle
    action = game.bot_strategy.choose(actions:game.legal_actions(view,'Alice'), actor:'Alice',
      game:game, replay:view, random_source:GameRoomRandom::SeededSource.new(31))
    assert(%w[100:8 75:2 50:1].include?(action['card']) && action['action']=='play', 'Leave a route to 1000')
  end
end

test('a permanently blocked right of way cannot keep a recycled round running') do
  game = GameRoomGames::MilleBornes.new
  cards = game.class::CARD_ORDER.to_h { |type| ["#{type}_cards", 0] }
  rules = game.new_game_options(cards.merge('custom_deck'=>true, 'recycle_discard'=>true,
    '100_cards'=>11, 'right_of_way_cards'=>1, 'accident_cards'=>1))
  equal(nil, game.validation_error(rules, player_count:2), 'Legal 13-card deck')
  fixture = Fixture.new(players:%w[Alice Bob], options:rules)
  fixture.events << MilleBornesTest.event(1,'Alice','deal',"1|#{'1'.rjust(32,'0')}")
  take = lambda do |actor, action, card=nil|
    replay = fixture.replay
    selection = game.legal_actions(replay, actor).find { |a| a['action']==action && a['card']==card }
    assert(selection, "No #{action} #{card} for #{actor}")
    fixture.act(actor, selection)
  end
  take.call('Alice','draw')
  take.call('Alice','play','right_of_way:1')
  take.call('Alice','discard','100:1')
  take.call('Bob','draw')
  before = take.call('Bob','play','accident:1')
  assert(before.state[:reaction], 'Still allow a safety response')
  updated = take.call('Alice','discard','100:2')
  equal(:round_complete, updated.state[:phase], 'Permanently broken vehicle did not end the round')
  fixture.session['options'] = JSON.generate(rules.reject { |key,_| key=='check_remaining_repairs' })
  equal(:awaiting_draw, fixture.replay.state[:phase], 'Existing deals must replay as recorded')
end

test('all forward routes use validated public deck counts and ignore other hands') do
  setup = {'custom_deck'=>true, '25_cards'=>1, '50_cards'=>0, '75_cards'=>1, '100_cards'=>2, '200_cards'=>100}
  fixture = Fixture.new(options:setup)
  game, state = fixture.game, fixture.scenario
  state[:spent] = %w[75:1 100:1 go:1]
  cards = [25,100,200]
  state[:hands].delete('Bob')
  replay = fixture.snapshot(state)
  calls = 0
  normalize = game.method(:normalize_options)
  game.define_singleton_method(:normalize_options){|values| calls += 1; normalize.call(values)}
  # Independent small oracle enumerates actual combinations, not reducer bit masks.
  (0..1000).step(25) do |miles|
    (0..2).each do |used|
      cards.each do |played|
        next if played == 200 && used == 2
        left = [25,100].reject{|value|value==played} + [200]*(2-used-(played==200 ? 1 : 0))
        sums = (0..left.length).flat_map{|n|left.combination(n).map(&:sum)}
        expected = sums.include?(1000-miles-played)
        actual = game.send(:bot_finish_possible?,replay,{miles:miles,two_hundreds:used},played.to_s)
        equal(expected, actual, "Finish after #{miles}+#{played}, #{used} two hundreds")
      end
    end
  end
  equal(0,calls,'An in-progress game should not reparse and validate table options per candidate')
end
