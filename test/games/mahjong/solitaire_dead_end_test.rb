require_relative '../../support/assertions'
require_relative '../../support/mahjong_game'
require_relative '../../../games/mahjong'
include GameRoomTest::Assertions
include MahjongGameTest

{'terraces'=>[4,44], 'flat'=>[0,60]}.each do |layout,(seed,remaining)|
  game = GameRoomGames::Mahjong.new
  repo = MahjongGameTest::Repository.new
  session = {'id'=>45,'players'=>['Alice'],'options'=>JSON.generate('variant'=>'solitaire','layout'=>layout)}
  ctx = GameRoomGames::ActionContext.new(session_id:45,random_source:MahjongGameTest::RandomSource.new)
  view = game.replay(session,[],repo)
  rows = []
  commit = lambda do |choice|
    status,plan = game.action_for(choice,view,'Alice',context:ctx)
    assert_equal(:ok,status)
    rows << mahjong_event(rows.size+1,plan.events.fetch(0))
    view = game.incremental_replay(view,session,[rows.last],repo)
  end
  commit.call(game.automatic_action(view,'Alice',context:ctx))
  rng=Random.new(seed)
  until (choices=game.legal_actions(view,'Alice')).empty?
    commit.call(choices.fetch(rng.rand(choices.size)))
  end
  assert_equal(remaining,view.state[:board].remaining.size)
  assert(!view.finished?, 'A blocked layout was automatically ended')
  hint='No matching pairs are available. The last move can be undone.'
  cold=game.replay(session,rows,repo)
  assert_equal(cold.history,view.history)
  assert_equal(1,view.history.count{|item|item.text==hint})
  %w[Alice Observer].each do |viewer|
    assert_equal([hint], Array(game.describe_event_for_display(rows.last,repo,view,viewer)))
    assert(Array(game.describe_event_for_display(rows[-2],repo,view,viewer)).empty?)
    assert(Array(game.describe_event_for_display(rows.last.merge('actor'=>'Other'),repo,view,viewer)).empty?)
    progress=game.surface_spec(view,viewer).parts.find{|part|part.id=='progress'}.surface.value
    reminder=game.custom_game_shortcuts(view,viewer).find{|item|item.key=='m'}.message
    assert_equal(progress,reminder)
    assert(progress.end_with?(hint))
  end
  commit.call({'kind'=>'command','action'=>'undo','turn'=>view.state[:turn]})
  assert_equal(1,game.legal_actions(view,'Alice').size)
  assert(!game.surface_spec(view,'Alice').parts.last.surface.value.include?(hint))
  assert(Array(game.describe_event_for_display(rows.last,repo,view,'Alice')).empty?)
end
puts 'PASS both solitaire layouts: one dead-end notice, progress, spectators, cold replay and undo'
