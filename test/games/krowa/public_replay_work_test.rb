require_relative '../../support/krowa'

players = %w[Alice Bob Carol]
match = KrowaTestGame.new(variant: 'race', players: players)
match.automatic
%w[las dom rak].each do |word|
  players.each do |actor|
    assert(match.guess(actor,word) == :ok && match.automatic == :ok, 'Could not produce ordinary race attempts')
  end
end
repo = match.repository
repo.define_singleton_method(:replay_authentication_identity) { :owned_race }
game = match.game
applied = 0
original = game.method(:apply_event)
game.define_singleton_method(:apply_event) { |*args| applied += 1; original.call(*args) }
original_state = match.replay.state
log = GameRoomSnapshot::EventLog.from_owned(match.events.first(match.events.size-1).map(&:dup))
first = game.replay(match.session, log, repo)
before = applied
more = GameRoomSnapshot::EventLog.from_owned(log.to_a + [match.events.last.dup], previous: log)
result = game.replay(match.session, more, repo)
assert(applied == before+1 && result.state == original_state && result.accepted_events == more, 'Append replayed an old race')
assert(result.state[:solution].nil? && result.state[:nonce].nil? && result.state[:last_solution].nil?, 'An unrevealed solution escaped the vault')
result.state[:attempts].clear
fresh = game.replay(match.session, more, repo)
assert(applied == before+1 && fresh.state == original_state && first.state[:attempts].size+1 == fresh.state[:attempts].size, 'Repeated read reran events or returned shared mutable state')
last = more.last
assert(game.describe_event(last,repo,fresh,'Bob').empty?, 'A participant heard a rival attempt')
assert(game.describe_event(last,repo,fresh,'Carol') == game.describe_event(last,repo,fresh,'Spectator') && !game.describe_event(last,repo,fresh,'Carol').empty?, 'Known/observer attempts disappeared')
altered = more.map(&:dup)
altered[2]['actor'] = 'Outsider'
corrected = GameRoomSnapshot::EventLog.from_owned(altered)
changed = game.replay(match.session, corrected, repo)
assert(changed.accepted_events.size < fresh.accepted_events.size && changed.state == game.replay(match.session, altered, repo).state, 'A changed earlier row reused invalid scores')
puts 'PASS Krowa race: incremental and identical reads, privacy, independent state, and altered-prefix reconstruction'
