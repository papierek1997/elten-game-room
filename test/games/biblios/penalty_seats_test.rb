require_relative "../../support/biblios"
require_relative "../../../lib/saved_games"

# Play the actual Gift phase and decline the first winning bid. Replaying a
# penalty must not draw again when the name controlling a seat changes.
game = GameRoomGames::Biblios.new
repository = GameRoomSavedGameArchive::ReplayRepository.new
old = game.options_from_json('{"penalty":"bluff"}')
assert(!old.key?("seat_penalty"), "A legacy penalty would be redrawn")
%w[bluff full].each do |penalty|
  players = ["Alice", GameRoomParticipants.bot_id(10, 1, name_token: "pl20"), "Carol"]
  session = {"__players" => players, "options" => JSON.generate(game.new_game_options("penalty" => penalty))}
  events = []
  replay = game.replay(session, events, repository)
  context = context_for
  200.times do
    actor = replay.current_player || players.first
    phase = replay.state[:phase]
    action = case phase
    when :setup then game.automatic_action(replay, players.first)
    when :auction then {"action" => "bid", "amount" => replay.state[:high].zero? ? 1 : "pass"}
    when :pay then {"action" => "pay", "cards" => "[]"}
    else game.legal_actions(replay, actor).first
    end
    replay = append_action(game, session, repository, events, replay, actor, action, context)
    break if phase == :pay
  end
  entry = replay.history.find { |item| item.kind == :penalty }
  assert(entry && entry.value[:lost].size == (penalty == "full" ? 2 : 1), "missing #{penalty} penalty")
  hands = replay.state[:hands].values_at(*players)
  replaced = players.dup
  replaced[penalty == "full" ? 2 : 1] = "Dave"
  changed = session.merge("__initial_players" => players, "__players" => replaced,
    "__seat_changes" => [{"id" => events.last["id"] + 1, "players" => replaced}])
  after = game.replay(changed, events, repository)
  assert(after.accepted_events == events, "replacement dropped actions")
  assert(after.history.find { |e| e.kind == :penalty }.value == entry.value, "history changed after substitution")
  assert(after.state[:hands].values_at(*replaced) == hands, "#{penalty} penalty changed after substitution")

  memory = Object.new
  def memory.update_json(_path, default:); yield(@root ||= default); end
  def memory.read_json(_path, default:); @root || default; end
  archive = SavedGames.new(memory, owner: "Alice")
  row = archive.put(game: game, table: {"owner" => "Alice", "name" => "Biblios"},
    snapshot: Struct.new(:session, :events).new(session, events), repository: repository, now: 1_800_000_000)
  data = archive.restored_data(row, game: game, table_id: 20, now: 1_800_000_001)
  assert(data[:players][1] != players[1], "the bot kept its old table identifier")
  restored = game.replay(session.merge("__players" => data[:players]), data[:events], repository)
  assert(restored.state[:hands].values_at(*data[:players]) == hands, "#{penalty} penalty changed after restore")
end
