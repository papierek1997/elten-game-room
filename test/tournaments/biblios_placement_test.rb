require_relative '../support/biblios'
require_relative '../../lib/tournaments/game_result'
require_relative '../../lib/tournaments/standings'

g = GameRoomGames::Biblios.new
type = GameRoomTournaments::GameResult
# Gift to self, then the common pool where possible; pass all auctions.
[[%w[Alice Bob Carol], %w[Bob Alice Carol], [7,6,2]],
 [%w[Alice Bob Carol Dave], %w[Carol Alice Bob Dave], [8,3,3,3]]].each do |names, order, points|
  repo = NewGames116Repository.new(names)
  opts = g.normalize_options({})
  session = {'options'=>JSON.generate(opts)}
  raw = []
  ctx = context_for
  current = g.replay(session, raw, repo)
  until current.finished?
    actor = current.current_player || names.first
    moves = g.legal_actions(current, actor)
    move = case current.state[:phase]
           when :setup then g.automatic_action(current, actor)
           when :allocate then moves.find { |m| m['place']=='self' } || moves.find { |m| m['place']=='public' } || moves.last
           else moves.first
           end
    raise 'A legal finish is missing' unless move && raw.size < 300
    current = append_action(g,session,repo,raw,current,actor,move,ctx)
  end
  raise unless order.map { |p| g.participant_scores(current).fetch(p) } == points
  arguments = {game:g, replay:current, players:names.map { |p| {'account'=>p.downcase} },
    options:opts, events:raw, event_count:raw.size}
  old = type.from_replay(**arguments, result_policy:type::WINNING_UNITS_RESULT_POLICY)
  result = type.from_replay(**arguments, result_policy:type::CURRENT_RESULT_POLICY)
  raise 'Existing v8 result was rewritten' if old.key?('places')
  raise 'Library tiebreakers lost or published as small points' unless result['scores'].nil? &&
    result['places'] == order.map { |p| [p.downcase] }
  raise 'Stale bid after auction finished' unless g.shortcut_feature_data(:bidding,current,'Watcher')[:message] == 'There is no auction in progress.'
end
puts 'PASS complete three/four-seat Biblios tournament places, legacy receipts and auction shortcut'
