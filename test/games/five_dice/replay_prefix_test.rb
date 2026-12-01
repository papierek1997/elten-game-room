require_relative '../../support/cat_head_tail'
require_relative '../../../games/kosciane'
require_relative '../../../games/balut'

class FiveDiceCountingRepository < CatHeadTailRepository
  attr_accessor :epoch, :invalid_actor, :reads

  def replay_authentication_identity; epoch; end
  def event_id(row); self.reads = reads.to_i + 1; super; end
  def actor_of(row, session = nil); row['id'] == invalid_actor ? 'Visitor' : super; end
end

def public_result(game, replay)
  details = replay.state.dup
  if (match = details[:match_model])
    details[:match_model] = replay.players.map { |p| [match.sheet(p), match.bonuses(p), match.total(p)] }
  end
  [replay.players, replay.current_player, replay.winner, replay.draw,
    replay.accepted_events.to_a, replay.history.to_a, details, game.participant_scores(replay)]
end

def equivalent_replay(game, session, log, repo)
  fast = game.replay(session, log, repo)
  reference = game.class.new.replay(session, Array.new(log), repo)
  assert(public_result(game, fast) == public_result(game, reference),
    "#{game.id}: sealed and fresh replay disagree")
  fast
end

players = %w[A B C D]
games = {GameRoomGames::Kosciane.new => %w[6 chance triple four poker pair 6 chance pair],
  GameRoomGames::Balut.new => %w[sixes choice straight full_house fives fours balut choice sixes],
  GameRoomGames::Yahtzee.new => GameRoomGames::Yahtzee::STANDARD_CATEGORIES.first(9)}
games.each do |game, categories|
  repo = FiveDiceCountingRepository.new(players)
  repo.epoch = 1
  session = {'id'=>811, 'options'=>JSON.generate(game.default_options), '__game_revision'=>44}
  rows = []
  categories.each do |category|
    players.each do |player|
      rows << cht_event(rows.size + 1, player, 'roll', '6,6,6,6,6')
      rows << cht_event(rows.size + 1, player, 'score', category)
    end
  end
  [63,64].each { |n| equivalent_replay(game, session, GameRoomSnapshot::Log.from_owned(rows.first(n)), repo) }
  prefix = GameRoomSnapshot::Log.from_owned(rows[0...-1])
  full = GameRoomSnapshot::Log.from_owned(rows, previous: prefix)
  equivalent_replay(game, session, prefix, repo)
  repo.reads = 0
  current = game.replay(session.merge('__game_revision'=>45), full, repo)
  assert(current.accepted_events.size == rows.size && repo.reads <= 2,
    "#{game.id}: one new move re-authenticated #{repo.reads} old or new rows")
  current.state[:dice].clear
  equivalent_replay(game, session, full, repo)
  equivalent_replay(game, session, prefix, repo)
  corrected_rows = Array.new(rows)
  corrected_rows[32] = corrected_rows[32].merge('value'=>'1,1,1,1,1')
  corrected = GameRoomSnapshot::Log.from_owned(corrected_rows)
  changed = equivalent_replay(game, session, corrected, repo)
  assert(changed.history != current.history, 'Equal persistent IDs masked a corrected earlier roll')
  other = FiveDiceCountingRepository.new(players)
  other.invalid_actor, other.epoch = 34, repo.epoch
  rejected = equivalent_replay(game, session, corrected, other)
  assert(rejected.accepted_events != changed.accepted_events, 'A different repository reused an old actor')
  other.invalid_actor, other.epoch = nil, 2
  assert(equivalent_replay(game, session, corrected, other).accepted_events == changed.accepted_events,
    'A changed authenticated identity did not revalidate the earlier score')
  equivalent_replay(game, session.merge('id'=>812), full, repo)
  equivalent_replay(game, session.merge('callback'=>-> {}), full, repo)
end
puts 'PASS authenticated five-dice append cost, handover, correction, rewind and owned replay state'
