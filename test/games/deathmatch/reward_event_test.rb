require 'json'
def _(text); text; end
require_relative '../../../games/deathmatch'
require_relative '../../../lib/game_repository'
require_relative '../../support/deathmatch_rules'

module DeathmatchRewardEventTest
  extend self
  R = GameRoomDeathmatch::RewardEvent
  P = GameRoomDeathmatch::Progression
  def assert(value, message); raise message unless value; end
  game = GameRoomGames::Deathmatch.new
  f = DeathmatchRulesTest
  repo = GameRepository.new(nil, transport: f::Transport.new)
  players = %w[Alice Bob Carol]
  session = f.session(players: players)
  receipt = {'day' => '2026-10-09', 'private' => true, 'active' => [true, true, true],
    'levels' => [1, 11, 11], 'assists' => [2]}
  value = R.encode({id: 1, killer: 0, victim: 1}, receipt)
  assert(value.length <= GameRepository::MAX_VALUE_LENGTH, 'XP exceeded the existing wire limit')
  replay = game.replay(session, [f.event('dm_kill', value)], repo)
  assert(replay.state[:scores] == [1, 0, 0], 'Reward metadata changed scoring')
  rows = replay.state[:rewards]
  assert(rows.length == 2 && rows.map { |row| row['account'] } == %w[alice carol], 'Kill or assist recipient lost')
  assert(GameRoomDeathmatch::ProgressionLedger.new([rows[0].merge('__id' => 1)]).total == 5 * P::SCALE, 'Private kill XP incorrect')
  assert(GameRoomDeathmatch::ProgressionLedger.new([rows[1].merge('__id' => 2)]).total == P::SCALE, 'Private assist XP incorrect')
  again = game.replay(session, [f.event('dm_kill', value), f.event('dm_kill', value, id: 2)], repo)
  assert(again.state[:rewards] == rows, 'Repeated kill awarded XP twice')
  assert(game.replay(session, [f.event('dm_kill', value, author: 'Bob')], repo).state[:rewards].empty?, 'Visitor published XP')
  assert(game.replay(session, [f.event('dm_kill', R.encode({id: 1, killer: 0, victim: 1}, receipt.merge('active' => [true, true, false], 'assists' => [])))], repo).state[:rewards].empty?, 'Wrong active roster accepted')
  bot_session = f.session(players: ['Alice', 'Bob', 'bot:9:1'])
  bot_value = R.encode({id: 1, killer: 0, victim: 1}, receipt.merge('assists' => []))
  assert(game.replay(bot_session, [f.event('dm_kill', bot_value)], repo).state[:rewards].empty?, 'Human kill with participating bot awarded XP')
  [value + '!', value.sub('|', '||'), '1:0:1|e30', '1:0:1|', '0:0:1', '1:0:0'].each do |bad|
    assert(R.decode(bad).nil?, "Malformed event accepted: #{bad}")
  end
  maximum = R.encode({id: 2_147_483_647, killer: 0, victim: 7},
    receipt.merge('active' => Array.new(8, true), 'levels' => Array.new(8, 65_535), 'assists' => (1..6).to_a))
  assert(maximum.bytesize <= 64 && R.decode(maximum)[3]['levels'].length == 8, 'Eight-player evidence exceeds wire budget')
  puts 'PASS reward event: fixed wire budget, historical recipients, private kills/assists, bots, forged and repeated events'
end
