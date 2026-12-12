require_relative "../../support/krowa_services"

run = KrowaTestGame.new
tables = KrowaTestTables.new
store = GameRoomGames::KrowaServerStore.new(server_tables: tables, bank: run.bank, user: "Alice")
assert(store.record_daily_open("2026-09-18") == :opened, "daily first start denied")
assert(store.record_daily_open("2026-09-18") == :already_used, "daily second start permitted")
daily_table = tables.fetch("krowa_daily_completions")
daily_table.concurrent_first = true
assert(store.record_daily_open("2026-09-19") == :already_used, "concurrent later claim won")
tables.enabled = false
assert(store.record_daily_open("2026-09-20") == :unavailable, "unchecked tables enable daily")
tables.enabled = true
calls = 0
guard = GameRoomGames::KrowaDailyAccess.new(run.program, user: "Alice", store: store,
  fetch: -> { calls += 1; Time.utc(2026, 9, 20, 22, 30) })
assert(guard.consume("variant" => "random") == true && calls.zero?, "non-daily start requests network")
options = {"variant" => "daily"}
assert(guard.consume(options) { 'Seating changed' } == 'Seating changed' && !options.key?('__daily_day') &&
  daily_table.rows.none? { |row| row['day_key'] == 20260921 }, "A failed last roster check consumed the attempt")
assert(guard.consume(options) == true && options["__daily_day"] == "2026-09-21", "wrong Warsaw date")
assert(guard.consume(options).is_a?(String) && calls == 3, "stale prepared day or repeat start")
winter = GameRoomKrowa::WarsawDate.today_id(clock: -> { Time.utc(2026, 12, 1, 23, 30) })
assert(winter == "2026-12-02", "winter Warsaw date")
daily_table.lost_ack = true
lost_guard = GameRoomGames::KrowaDailyAccess.new(run.program, user: "Alice", store: store,
  fetch: -> { Time.utc(2026, 9, 22, 12) })
lost_options = {"variant" => "daily"}
first_message = lost_guard.consume(lost_options)
assert(first_message.is_a?(String) && first_message.include?("today's attempt") && !lost_options.key?("__daily_day"),
  "An uncertain write started a game or promised that the attempt was not used")
assert(lost_guard.consume(lost_options).include?("Come back tomorrow"), "lost daily acknowledgement allowed a second attempt")
assert(daily_table.rows.count { |row| row["day_key"] == 20260922 } == 1, "daily retry duplicated the claim")

daily_table.define_singleton_method(:select) do |**query|
  if query[:order] == [['__id', 'asc']] && (@retry_read ||= 0).zero?
    @retry_read += 1
    raise IOError, 'lost confirmation read'
  end
  super(**query)
end
assert(store.record_daily_open("2026-09-23") == :opened, "A transient read after a known insertion consumed the day")
assert(daily_table.rows.count { |row| row["day_key"] == 20260923 } == 1, "Confirmation repeated the insert")
daily_table.singleton_class.remove_method(:select)

code = "a" * 64
rounds = [{word: "kot", attempts: 2, solved: true}, {word: "las", attempts: 3, solved: true}, {word: "dom", attempts: 24, solved: false}]
details = tables.fetch("krowa_tower_rounds")
summaries = tables.fetch("krowa_tower_scores")
details.fail_after = 1
assert(store.publish_tower(run_code: code, participants: %w[Alice Bob], rounds: rounds) == :unavailable, "partial details reported success")
assert(details.rows.length == 1 && summaries.rows.empty?, "incomplete ranking made public")
details.fail_after = nil
summaries.lost_ack = true
assert(store.publish_tower(run_code: code, participants: %w[Alice Bob], rounds: rounds) == :published, "lost summary ack not resolved")
assert(store.publish_tower(run_code: code, participants: %w[Alice Bob], rounds: rounds) == :unchanged, "repeat publication duplicated run")
assert(details.rows.length == 3 && summaries.rows.length == 1, "duplicate publication rows")
assert(store.tower_rounds(code, user: "Alice").length == 3, "round detail lookup")
# No truncated 32-bit run key and no mixing another account's details.
details.user = "Bob"
details.insert("run_code" => code, "round" => 1, "word" => "rak", "attempts" => 1, "solved" => 1)
assert(store.tower_rounds(code, user: "Alice").first["word"] == "kot", "accounts mixed")
details.user = "Alice"
long_code = "b" * 64
501.times { |index| details.insert("run_code" => long_code, "round" => index + 1, "word" => "kot", "attempts" => 1, "solved" => 1) }
assert(store.tower_rounds(long_code, user: "Alice").length == 501, "tower details truncated at page boundary")
assert(details.queries.any? { |query| query[:offset] == 500 }, "pagination did not advance")

profile = GameRoomGames::KrowaProfile.new(run.program, user: "Alice")
run.automatic
assert(run.guess("Alice", "xyz", adding: true) == :ok, "custom noun addition")
run.automatic
profile.observe(run.replay)
profile.remove_dictionary(["xyz"])
writes = run.program.writes
3.times { profile.observe(run.replay) }
assert(!profile.data["dictionary"].include?("xyz") && run.program.writes == writes, "removed noun resurrected or idle disk writes")
other = KrowaTestGame.new(program: run.program)
other.context.session_id = 50
other.automatic; other.guess("Alice", "xyz", adding: true); other.automatic
profile.observe(other.replay)
assert(profile.data["dictionary"].include?("xyz"), "explicit re-add denied")
profile.remove_dictionary(["xyz"])
profile = GameRoomGames::KrowaProfile.new(run.program, user: "Alice")
profile.observe(run.replay); profile.observe(other.replay)
assert(!profile.data["dictionary"].include?("xyz"), "older replay undid a later removal")
assert(GameRoomGames::KrowaProfile.new(run.program, user: "Bob").data["dictionary"].empty?, "dictionary crosses accounts")

program = KrowaAudioProgram.new
audio = GameRoomAudio.new(program, game_id: "krowa")
audio.update("krowa-single"); audio.play("krowa-success")
assert(program.sounds.empty? && program.effects.length == 1, "Krowa defaults must enable effects but not music")
assert((program.effects.first[1][:volume] - 0.7).abs < 0.00001, "default effect volume changed")
audio.save("music" => true, "effects" => true, "music_volume" => 40, "effects_volume" => 70)
program.level = 0.2
audio.update("krowa-single"); audio.play("krowa-success")
assert((program.sounds.last.volume - 0.08).abs < 0.00001, "music ignores shared volume")
assert((program.effects.last[1][:volume] - 0.14).abs < 0.00001, "effect ignores shared volume")
mix_reads = 0
program.define_singleton_method(:game_room_sound_volume) { |asset| mix_reads += 1; super(asset) }
held_stream = program.sounds.last
25.times { audio.update("krowa-single") }
assert(mix_reads == 25 && program.sounds.last.equal?(held_stream) && held_stream.plays == 1,
  "An unchanged music tick must sample the current gain once without restarting the stream")
music_gain = 0.5
program.define_singleton_method(:game_room_music_gain) { music_gain }
audio.update("krowa-single"); audio.play("krowa-success")
assert((held_stream.volume - 0.04).abs < 0.00001 && (program.effects.last[1][:volume] - 0.14).abs < 0.00001,
  "The soundtrack gain changed Krowa's effects or missed the running music")
music_gain = 0
audio.update("krowa-single")
assert(held_stream.volume.zero? && !held_stream.closed && held_stream.plays == 1, "Music-only mute restarted Krowa's stream")
program.enabled = false
audio.update("krowa-single"); audio.play("krowa-success")
assert(program.sounds.last.closed && program.effects.length == 3, "shared mute ignored")
program.enabled = true; program.level = 0
audio.update("krowa-single"); audio.play("krowa-success")
assert(program.effects.length == 3, "zero volume still plays")
program.level = 1.0
audio.save("effects" => false)
audio.play("krowa-success")
assert(program.effects.length == 3, "explicitly disabled Krowa effects still play")
audio.close
puts "Krowa: daily account claim/date, partial ranking/retry/pagination, dictionary removal, shared audio controls OK"
