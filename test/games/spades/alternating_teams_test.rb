require_relative '../../support/elten_array_shuffle'
require_relative '../../support/assertions'
require_relative '../../../games/spades'
require_relative '../../../lib/game_simulation'
include GameRoomTest::Assertions

[[2, [0,0,1,1], %w[A C B D]], [2, [0,0,1,1,2,2], %w[A C E B D F]],
 [3, [0,0,0,1,1,1], %w[A D B E C F]]].each do |size, teams, seats|
  game = GameRoomGames::Spades.new
  roster = ('A'..'F').first(teams.size)
  assigned = game.with_team_assignment({'team_size'=>size}, players:roster, seats:teams)
  opts = game.game_start_options(assigned, players:roster)
  assert_equal(true, opts['alternating_team_order'])
  session = {'options'=>JSON.generate(opts)}
  repo = GameRoomSimulation::Repository.new(roster)
  records = [{'id'=>1, 'actor'=>'A', 'action'=>'deal', 'value'=>'1|0|000102030405060708090a0b0c0d0e0f'}]
  view = game.replay(session, records, repo)
  assert_equal(seats, view.state[:seats])
  assert_equal(roster, view.players)
  seats.rotate.each_with_index do |actor, i|
    assert_equal(actor, view.current_player)
    bid = i.zero? ? 0 : 1
    records << {'id'=>records.size+1, 'actor'=>actor, 'action'=>'bid', 'value'=>bid.to_s}
    old, view = view, game.replay(session, records, repo)
    cues = game.event_sound_cues(event:records.last, before_replay:old, after_replay:view,
      history:GameRoomSnapshot.history_for_event(view.history, records.size), viewer:'Observer', random_variant:0)
    assert_equal(bid.zero? ? 'duck_memory_bell' : nil, cues)
  end
  seats.rotate.each do |actor|
    assert_equal(actor, view.current_player)
    card = game.legal_actions(view, actor).first.fetch('card')
    records << {'id'=>records.size+1, 'actor'=>actor, 'action'=>'play', 'value'=>card}
    view = game.replay(session, records, repo)
  end
  state = view.state.dup
  state[:tricks] = state[:tricks].transform_values { 0 }.merge(seats[1]=>1)
  nil_player = seats[1]
  scoring = GameRoomGames::Spades::Scoring.new(roster, opts)
  unit = scoring.unit_ids.find { |id| scoring.members_for(id).include?(nil_player) }
  label = game.send(:unit_label, state, unit)
  summary = game.send(:round_information_text, state).lines.map(&:chomp)
  assert(summary.include?("#{label}: 0 of #{size-1}."), 'A nil trick was credited towards the regular team contract')
  assert_equal("Total: 1 of #{roster.size == 4 ? 13 : 8}.", summary.last, 'The total must count the nil trick')
  scoring.members_for(unit).each { |member| state[:bids] = state[:bids].merge(member => 0) }
  assert(game.send(:round_information_text, state).lines.map(&:chomp).include?("#{label}: 1 of 0."),
    'A team bidding only nil must still be able to hear that it took a trick')
end
puts 'PASS contiguous and alternating rosters; bids, play, V and exclusive nil audio in 4- and 6-player games'
