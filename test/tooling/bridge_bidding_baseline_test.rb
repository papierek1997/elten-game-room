require_relative '../../tools/benchmark-bridge-bidding'

inline = "module GameRoomGames\n  class BridgeStrategy; class Bidding; def self.marker; :old; end; end; end\nend"
split = "require_relative 'bidding'\nmodule GameRoomGames\n class BridgeStrategy\n  Bidding = BridgeBidding\n end\nend"
bidder = "module GameRoomGames\n class BridgeBidding; def self.marker; :split; end; end\nend"
[{ 'games/bridge/bot.rb'=>inline }, { 'games/bridge/bot.rb'=>split, 'games/bridge/bidding.rb'=>bidder }].each do |files|
  reads = []
  strategy = BridgeBiddingBenchmark.bidder_at_revision('fixture') { |path| reads << path; files.fetch(path) }
  raise 'Read a dependency from the wrong revision' unless reads == files.keys
  raise 'Compared the working-tree bidder with itself' if strategy.equal?(GameRoomGames::BridgeStrategy::Bidding)
  raise 'Wrong baseline bidder' unless strategy.marker == (files.size == 1 ? :old : :split)
end
puts 'PASS isolated bridge bidding baseline: inline and split revisions both use their own bidder'

rules = BridgeBiddingBenchmark::R
[[2,'H',0,false],[2,'H',1,true],[1,'N',2,true],[3,'N',0,true]].each do |level,strain,doubled,game|
  contract = rules::Contract.new(level: level, strain: strain, doubled: doubled, declarer: 0)
  [0,1].each do |down|
    counts = Hash.new(0)
    BridgeBiddingBenchmark.count_contract(counts, contract, contract.tricks_needed-down, 0)
    raise 'Wrong doubled game count' unless counts[:games] == (game ? 1 : 0) && counts[:games_made] == (game && down.zero? ? 1 : 0)
  end
end
north = %w[AS KS QS JS TS 9S 8S 7S 6S 5S AC AD KD]
south = %w[4S KH]
rest = (rules::DECK - north - south - %w[AH]).shuffle(random: Random.new(27002))
east = ['AH'] + rest.shift(12)
hands = [north,east,south+rest.shift(11),rest]
slam = rules::Contract.new(level: 7, strain: 'N', doubled: 1, declarer: 0)
cache = {}
[false,true].each do |planner|
  _, won = BridgeBiddingBenchmark.score(hands, slam, 'none', cache, planner: planner)
  raise 'Unbeatable opening ace never played in the benchmark' unless won < 13
end
ordinary = rules::Contract.new(level: 3, strain: 'N', doubled: 0, declarer: 0)
BridgeBiddingBenchmark.score(hands, ordinary, 'none', cache, planner: false)
raise 'Fast evaluator reused a grand slam for ordinary notrump' unless cache.size == 3
