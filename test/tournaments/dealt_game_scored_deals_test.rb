require_relative '../support/dealt_card_games'
require_relative '../../lib/tournaments/game_result'
include GameRoomTest::Assertions

def scored_checkpoint(table)
  table.game.tournament_scored_checkpoint(table.replay, options: table.state[:options])
end

# These are registered games going from a real deal to scoring, not manually
# assigned phase symbols. Do not equate any redeal or first count with a score.
cases = [['cribbage',3,{}], ['french_tarot',5,{'round_limit'=>2,'tarot_player_counts'=>true}],
  ['hearts',4,{}], ['belote',4,{}], ['jass',4,{}]]
cases.each do |id, count, options|
  table = GameRoomTest::DealtCardTable.new(id, count: count, options: options, seed: 1)
  phase_seen = []
  180.times do
    break if table.state[:phase] == :round_complete || table.replay.finished?
    assert_equal({'status'=>'none'}, scored_checkpoint(table), "#{id} published a partially scored deal")
    phase = table.state[:phase]
    phase_seen << phase
    actor = table.replay.current_player
    actions = table.game.legal_actions(table.replay, actor)
    if id == 'french_tarot' && phase == :bidding
      desired = table.state[:bid_count].zero? ? 'garde_sans' : 'pass'
      move = actions.find { |item| item['choice'] == desired }
    elsif id == 'belote' && phase == :bidding
      move = actions.find { |item| item['choice'] && item['choice'] != 'pass' } || actions.first
    else
      move = actions.first
    end
    assert(move && table.act(actor, move) == :ok, "#{id} could not reach scoring: #{phase}")
  end
  assert_equal(:round_complete, table.state[:phase], "#{id} did not reach a scored first deal")
  assert(phase_seen.include?(:manual_count)) if id == 'cribbage'
  checkpoint = scored_checkpoint(table)
  assert_equal('scored', checkpoint['status'], "#{id} forgot a completed deal")
  assert_equal([1, 'deal', (id == 'hearts' ? 'lower' : 'higher')], checkpoint.values_at('index','kind','order'))
  assert_equal(table.events.last.fetch('id'), checkpoint['event_id'])
  assert_equal(table.state.fetch(:scores), checkpoint.fetch('scores'))
  GameRoomTournaments::InterruptedOutcome.validate_checkpoint(checkpoint, table.state[:units])
  assert_equal(:ok, table.deal)
  assert_equal(checkpoint, scored_checkpoint(table), "#{id} lost the last completed deal at the next deal")
  assert(!checkpoint['scores'].equal?(table.state[:scores]), "#{id} kept a reference to mutable partial scores")
  if %w[cribbage jass].include?(id)
    70.times do
      break if table.state[:scores] != checkpoint['scores'] || table.state[:phase] == :round_complete
      actor = table.replay.current_player
      assert_equal(:ok, table.act(actor, table.game.legal_actions(table.replay, actor).first))
    end
    assert(table.state[:phase] != :round_complete && table.state[:scores] != checkpoint['scores'],
      "#{id} did not reach a genuinely different score during the next deal")
    assert_equal(checkpoint, scored_checkpoint(table), "#{id} replaced the completed deal with a partial score")
  end
end

table = GameRoomTest::DealtCardTable.new('french_tarot', count: 4, options: {'round_limit'=>2}, seed: 1)
4.times do
  actor = table.replay.current_player
  pass = table.game.legal_actions(table.replay, actor).find { |a| a['choice'] == 'pass' }
  assert_equal(:ok, table.act(actor, pass))
end
assert_equal(:round_complete, table.state[:phase])
assert_equal({'status'=>'none'}, scored_checkpoint(table), 'Passing without playing scored a tournament deal')
puts 'PASS card tournament deals: scored boundary, direction, frozen previous totals, and an unplayed redeal'
