require_relative '../games/catalog'
require_relative 'support/private_simulation'
require_relative 'support/model_contract'
require_relative 'support/uno_draw_contract'
require_relative 'support/historical_quiz'
include GameRoomTest::Assertions

corpus = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v1/histories.json'), encoding: 'UTF-8'))
assert_equal(1, corpus.fetch('schema'))
# Build 242 added four roster/team fields to Tysiac. The reviewed v2 capture
# preserves every prior action, event, actor and RNG value; only full replay
# hashes differ. Keep the original v1 reference for the other models.
tysiac = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/tysiac.json'), encoding: 'UTF-8'))
previous_tysiac = corpus.fetch('cases').find { |item| item.fetch('game') == 'tysiac' }
without_replay_hashes = lambda do |item|
  item.merge('steps' => item.fetch('steps').map { |step| step.reject { |key, _| key == 'replay' } },
    'final' => item.fetch('final').reject { |key, _| key == 'replay' })
end
assert_equal(without_replay_hashes.call(previous_tysiac), without_replay_hashes.call(tysiac), 'Tysiac roster fields must not replace the reference actions or RNG')
# Build 251 removed question counts from the Quiz category announcement.
# Comparing the reference source and current full replay showed only this
# history text and its derived key changing; actions, events and RNG agree.
previous_quiz_v2 = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/quiz.json'), encoding: 'UTF-8'))
previous_quiz = corpus.fetch('cases').find { |item| item.fetch('game') == 'quiz' }
assert_equal(without_replay_hashes.call(previous_quiz), without_replay_hashes.call(previous_quiz_v2), 'Quiz wording must not replace the reference actions or RNG')
# Confirmed-answer cleanup adds only session-bound public receipt metadata.
# The separate semantic test checks exact fields and all four historical v2
# full replay hashes on detached copies; both earlier corpora stay unchanged.
quiz = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v3/quiz.json'), encoding: 'UTF-8'))
assert_equal(without_replay_hashes.call(previous_quiz_v2), without_replay_hashes.call(quiz), 'Quiz cleanup must not replace the reference actions or RNG')
# The Poker presentation adds per-viewer deal lines and separates shown hands.
# Its reviewed PR reference retains every old action, event, actor and RNG value.
poker = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/poker.json'), encoding: 'UTF-8'))
previous_poker = corpus.fetch('cases').find { |item| item.fetch('game') == 'poker' }
assert_equal(without_replay_hashes.call(previous_poker), without_replay_hashes.call(poker), 'Poker wording must not replace the reference actions or RNG')
# Typed public bot evidence changes only the two metadata fields on existing
# bet/showdown history entries. The semantic regression reproduces all 17 old
# full hashes after removing precisely those additions, not game state/text.
poker_evidence = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v3/poker_bot_evidence.json'), encoding: 'UTF-8'))
(poker.fetch('steps') + [poker.fetch('final')]).each_with_index do |checkpoint, index|
  checkpoint['replay'] = poker_evidence.fetch(index.to_s)
end
# Categories adds pause, participant-departure and confirmed-cleanup metadata.
# A separate semantic regression verifies their exact values and reproduces
# both historical full replay hashes using detached copies.
previous_categories_v2 = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/categories.json'), encoding: 'UTF-8'))
categories = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v3/categories.json'), encoding: 'UTF-8'))
previous_categories = corpus.fetch('cases').find { |item| item.fetch('game') == 'categories' }
assert_equal(without_replay_hashes.call(previous_categories), without_replay_hashes.call(categories), 'Categories metadata must not replace the reference actions or RNG')
assert_equal(without_replay_hashes.call(previous_categories_v2), without_replay_hashes.call(categories),
  'The disabled per-category letter variant must not replace reference inputs, actions or RNG')
# Confirmed Scientific War reveals now retain public cleanup receipts across
# tricks. The semantic regression checks their exact historical commitments
# and reproduces every original full hash on a detached copy.
scientific_war = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/scientific_war.json'), encoding: 'UTF-8'))
previous_scientific_war = corpus.fetch('cases').find { |item| item.fetch('game') == 'scientific_war' }
assert_equal(without_replay_hashes.call(previous_scientific_war), without_replay_hashes.call(scientific_war), 'Scientific War cleanup must not replace the reference actions or RNG')
# The maintainer replaced Yahtzee's Joker/100-point rules outright. This trace
# contains no five-of-a-kind, so actions, scores, legal order and RNG must remain
# unchanged. Only the retired options and bonus bookkeeping leave the replay.
# Preserve the original corpus and inputs; the reviewed v2 records the new state.
yahtzee = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/yahtzee.json'), encoding: 'UTF-8'))
previous_yahtzee = corpus.fetch('cases').find { |item| item.fetch('game') == 'yahtzee' }
expected_yahtzee = without_replay_hashes.call(previous_yahtzee)
expected_yahtzee['session'] = previous_yahtzee.fetch('session').merge('options' => JSON.generate(
  JSON.parse(previous_yahtzee.fetch('session').fetch('options')).except('yahtzee_bonus', 'joker_rule')))
assert_equal(expected_yahtzee, without_replay_hashes.call(yahtzee), 'Yahtzee scoring cleanup must not replace the reference inputs, actions or RNG')
cases = corpus.fetch('cases').reject { |item| %w[tysiac quiz poker categories scientific_war yahtzee].include?(item.fetch('game')) } + [tysiac, quiz, poker, categories, scientific_war, yahtzee,
  JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v1/mille_bornes.json'), encoding: 'UTF-8'))]
# Bridge's shared private-hand integration changes ordinary hands from seat
# arrays to account-keyed hashes. All original actions, order and RNG remain.
bridge = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/bridge.json'), encoding: 'UTF-8'))
previous_bridge = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v1/bridge.json'), encoding: 'UTF-8'))
assert_equal(without_replay_hashes.call(previous_bridge), without_replay_hashes.call(bridge), 'Bridge hand storage must not replace the reference actions or RNG')
cases << bridge
cases << JSON.parse(File.read(File.join(__dir__, "fixtures/contracts/v1/mahjong-model.json"), encoding: "UTF-8"))
# The new-game presentation review changes history, not the moves, random
# stream, options, state or result. Replaying the original inputs on both
# versions confirmed that the complete replays agree with history removed.
# Keep the original fixture and override only the reviewed replay hashes.
new_games = %w[blackjack blackjack_dice bingo dice_poker liars_dice go roulette]
presentations = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/new_games_presentation.json'), encoding: 'UTF-8'))
assert((presentations.keys - new_games).empty?, 'Unexpected new-game presentation override')
feedback = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v3/new_games_feedback.json'), encoding: 'UTF-8'))
assert((feedback.keys - %w[kosciane balut backgammon]).empty?, 'Unexpected new-game feedback override')
# PR #71 adds per-column cue metadata, not scoring changes. The separate
# five-dice feedback contract reconstructs every old hash without that metadata.
dice_feedback = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v4/dice_general_feedback.json'), encoding: 'UTF-8'))
assert_equal(['kosciane'], dice_feedback.keys)
feedback.merge!(dice_feedback)
# Compared with 2943170 on the exact original inputs: only presentation history
# differs, including move metadata. Full state, moves, legal ordering and RNG agree.
presentations.merge!(feedback)
new_games += %w[kosciane balut french_tarot backgammon]
(%w[bouillabaisse scopa mania_pisania ludo_two_gates] + new_games).each do |id|
  if id == 'dice_poker'
    # The point-only variant was deliberately removed. This reviewed hidden
    # two-round trace retains the former chip game's moves, legal order and RNG.
    cases << JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/dice_poker_hidden.json'), encoding: 'UTF-8'))
    next
  end
  item = JSON.parse(File.read(File.join(__dir__, "fixtures/contracts/v1/#{id}.json"), encoding: 'UTF-8'))
  checkpoints = item.fetch('steps') + [item.fetch('final')]
  presentations.fetch(id, {}).each do |index, hash|
    position = Integer(index, 10)
    assert(position.between?(0, checkpoints.size - 1) && hash.match?(/\A[0-9a-f]{64}\z/),
      "Invalid #{id} presentation checkpoint #{index}")
    checkpoints.fetch(position)['replay'] = hash
  end
  cases << item
end
duck = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v1/duck_racing.json'), encoding: 'UTF-8'))
cash_auction = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v1/cash_auction.json'), encoding: 'UTF-8'))
# Set-qualified category announcements are the only difference in the original
# eight-auction trace. The separate feedback regression restores every old
# full hash without changing moves, state, legal order, actors or random draws.
cash_feedback = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/cash_auction_feedback.json'), encoding: 'UTF-8'))
cash_feedback.each do |index, hash|
  position = Integer(index, 10)
  assert(position.between?(0, cash_auction.fetch('steps').size - 1) && hash.match?(/\A[0-9a-f]{64}\z/))
  cash_auction.fetch('steps').fetch(position)['replay'] = hash
end
previous_darts = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v1/darts.json'), encoding: 'UTF-8'))
darts = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/darts.json'), encoding: 'UTF-8'))
darts_without_replay_hashes = lambda do |item|
  item.merge('steps' => item.fetch('steps').map { |step| step.reject { |key, _| key == 'replay' } })
end
expected_darts = darts_without_replay_hashes.call(previous_darts)
expected_darts['session'] = previous_darts.fetch('session').merge('options' => JSON.generate(
  JSON.parse(previous_darts.fetch('session').fetch('options')).except('mouse_input')))
assert_equal(expected_darts, darts_without_replay_hashes.call(darts),
  'Darts personal mouse preference must not replace the reference actions, state or RNG')
cases << JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v1/billiards.json'), encoding: 'UTF-8'))
%w[cribbage belote jass hearts].each do |id|
  item = JSON.parse(File.read(File.join(__dir__, "fixtures/contracts/v1/#{id}.json"), encoding: 'UTF-8'))
  if id == 'hearts'
    # An explicit default-limit option changes state, not the 100-point rules.
    # limit_contract_test reproduces every original hash without that one field
    # and verifies unchanged inputs, legal moves, actors and subsequent RNG.
    hashes = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/hearts_limit.json')))
    (item.fetch('steps') + [item.fetch('final')]).each_with_index do |checkpoint,index|
      checkpoint['replay'] = hashes.fetch(index.to_s)
    end
  end
  cases << item
end
# The RTS world advances on its own clock, like Pong. Its lobby, match and
# referee-handoff contracts exercise that clock rather than scripted turns.
assert_equal(:realtime, GameRoomGames::CATALOG.build('power_empires').tournament_execution_kind)
expected_ids = GameRoomGames::CATALOG.ids.reject { |id| %w[axel_pong audio_ball deathmatch power_empires].include?(id) }.sort
# Classic Cribbage and four-seat Tarot: replay the original inputs and keep
# every actor, legal-action digest, RNG value and serialized event. The
# multiplayer state and presentation add fields to the full-replay hash only.
card_variants = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v4/multiplayer_card_variants.json')))
assert_equal(%w[cribbage french_tarot], card_variants.keys.sort)
card_variants.each do |id, hashes|
  item = cases.find { |entry| entry.fetch('game') == id }
  checkpoints = item.fetch('steps') + [item.fetch('final')]
  hashes.each { |index, hash| checkpoints.fetch(Integer(index,10))['replay'] = hash }
end
# Ludo: two gates names its bases A and B instead of 1 and 2. Only that history
# text differs: base_letters_contract_test restores every original full hash
# and verifies unchanged inputs, events, legal moves, actors and RNG.
base_letters = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/ludo_two_gates_base_letters.json'), encoding: 'UTF-8'))
two_gates = cases.find { |entry| entry.fetch('game') == 'ludo_two_gates' }
two_gates_checkpoints = two_gates.fetch('steps') + [two_gates.fetch('final')]
base_letters.each { |index, hash| two_gates_checkpoints.fetch(Integer(index, 10))['replay'] = hash }
custom_games = [duck, cash_auction, darts].map { |item| item.fetch('game') }
reviewed_replays = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v5/stable_audit_replays.json')))
assert_equal(%w[belote billiards chess cribbage darts hearts jass kosciane mahjong mancala mania_pisania], reviewed_replays.keys.sort)
(cases + [darts]).each do |item|
  checkpoints = item.fetch('steps') + (item.key?('final') ? [item.fetch('final')] : [])
  reviewed_replays.fetch(item.fetch('game'), {}).each do |index, hash|
    position = Integer(index, 10)
    assert(position.between?(0, checkpoints.length - 1) && hash.match?(/\A[0-9a-f]{64}\z/) &&
      hash != checkpoints.fetch(position).fetch('replay'), "Invalid reviewed #{item.fetch('game')} checkpoint #{index}")
    checkpoints.fetch(position)['replay'] = hash
  end
end
assert_equal(expected_ids, (cases.map { |item| item.fetch('game') } + custom_games).sort, 'corpus must explicitly cover every turn-based game')
assert((ARGV - expected_ids).empty?, 'unknown game requested for contract verification')
cases = cases.select { |item| ARGV.include?(item.fetch('game')) } unless ARGV.empty?
cases.each do |item|
  game = GameRoomGames::CATALOG.build(item.fetch('game'))
  game.extend(GameRoomTest::HistoricalQuizQuestionProducer) if game.id == 'quiz'
  random = Random.new(item.fetch('seed'))
  SecureRandom.define_singleton_method(:hex) { |n = 16| Array.new(n) { random.rand(256).to_s(16).rjust(2, '0') }.join }
  env = GameRoomTest::PrivateSimulation.from_contract(game: game, item: item)
  reference = game.id == 'uno' ? GameRoomTest::UnoDrawContract : GameRoomTest::ModelContract
  item.fetch('steps').each_with_index do |step, index|
    # Simultaneous local-input games have no single active turn. The corpus
    # still verifies that actor field, and separately names each input writer.
    expected = step.reject { |key, _| %w[action action_actor].include?(key) }
    assert_equal(expected, reference.checkpoint(env), "#{game.id}, step #{index}: contract changed")
    assert_equal(:ok, env.step(step.fetch('action'), actor: step.fetch('action_actor', step.fetch('actor'))), "#{game.id}: action rejected")
  end
  assert_equal(item.fetch('final'), reference.checkpoint(env), "#{game.id}: final checkpoint changed")
  assert_equal(item.fetch('events'), env.events, "#{game.id}: serialized history changed")
  puts "#{game.id}: #{item.fetch('steps').length} transitions, full/incremental replay, input ownership, action order and RNG OK"
end

if ARGV.empty? || ARGV.include?('cash_auction')
  require_relative 'support/cash_auction_model_contract'
  assert_equal(cash_auction, GameRoomTest::CashAuctionModelContract.capture, 'Cash Auction native public protocol contract changed')
  puts 'cash_auction: eight auctions, competing bids, questions, carryover, chest settlement, cold/incremental replay, legal order and RNG OK'
end

if ARGV.empty? || ARGV.include?('duck_racing')
  require_relative 'support/duck_model_contract'
  assert_equal(duck, GameRoomTest::DuckModelContract.capture(legacy: true), 'Historical Duck public protocol contract changed')
  current_duck = JSON.parse(File.read(File.join(__dir__, 'fixtures/contracts/v2/duck_racing.json'), encoding: 'UTF-8'))
  assert_equal(current_duck, GameRoomTest::DuckModelContract.capture, 'Current Duck public protocol contract changed')
  puts 'duck_racing: historical ready/begin and current last-ready startup, three rolls, settlement, race continuation, full/incremental replay and RNG OK'
end

if ARGV.empty? || ARGV.include?('darts')
  require_relative 'support/darts_model_contract'
  assert_equal(darts, GameRoomTest::DartsModelContract.capture,
    'Darts start, throws, tie-break or replay contract changed')
  puts 'darts: durable seed, two three-dart turns, sudden death, full replay, input ownership, action order and RNG OK'
end
