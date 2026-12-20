require "digest"
require "json"
require_relative 'attempt_history'

module GameRoomGames
  # Separate account-scoped local profile. The Game Room event stack remains
  # the only source of match state; this is just vocabulary and a solo gallery.
  class KrowaProfile
    attr_reader :data

    def initialize(program, user:)
      @program, @user = program, user.to_s
      directory = "krowa/accounts/#{Digest::SHA256.hexdigest(@user.downcase)}"
      @path = "#{directory}/profile.json"
      @tower_notice_path = "#{directory}/word-tower-notice.json"
      stored = program.read_json(@path, default: {})
      @data = {"dictionary" => [], "dictionary_events" => {}, "gallery" => {}, "daily" => []}.merge(stored.is_a?(Hash) ? stored : {})
      # Retain every processed addition, not just the most recent one per
      # noun. Reopening an older match must not undo a deliberate removal.
      markers = @data["dictionary_events"].is_a?(Hash) ? @data["dictionary_events"] : {}
      @data["dictionary_events"] = markers.to_h do |key, value|
        [value.is_a?(String) ? value : key, true]
      end
    end

    def observe(replay)
      changes = {}
      additions = dictionary_additions(replay)
      unless additions.empty?
        changes["dictionary_events"] = @data["dictionary_events"].merge(additions.to_h { |_, identity, _| [identity, true] })
        words = additions.filter_map { |word, _, processed| word unless processed }
        changes["dictionary"] = @data["dictionary"] | words unless words.empty?
      end
      note_solo_result(changes, replay.state)
      persist(changes)
    end

    def remove_dictionary(words)
      removed = words.to_a.map { |word| word.to_s.downcase }
      original = @data["dictionary"]
      remaining = original.reject { |word| removed.include?(word.to_s.downcase) }
      return false if remaining.size == original.size
      persist("dictionary" => remaining)
    end

    def word_tower_notice_read?
      @program.read_json(@tower_notice_path, default: {}) == {"read" => true}
    end

    def mark_word_tower_notice_read
      raise IOError, "Cannot save Word Tower notice preference" if @program.write_json(@tower_notice_path, {"read" => true}) == false
    end

    private

    def persist(changes)
      return false if changes.empty?
      proposed = @data.merge(changes)
      raise IOError, "Cannot save Krowa profile" if @program.write_json(@path, proposed) == false
      @data.replace(proposed)
      true
    end

    def note_solo_result(changes, state)
      variant = state[:options]["variant"]
      return unless %w[random daily].include?(variant)
      own = state[:results].find { |name, _result| name.to_s.casecmp(@user).zero? }
      return unless own
      if variant == "daily"
        return if @data["daily"].include?(state[:day])
        changes["daily"] = @data["daily"] + [state[:day]]
      end
      player, result = own
      return unless result[:solved]
      trial = state[:attempts].find { |item| item[:player] == player && item[:matches] == state[:length] }
      return unless trial
      word = trial[:word]
      best = @data["gallery"][word]
      return if best && (best["attempts"] < result[:attempts] || (best["attempts"] == result[:attempts] && !best["words"].nil?))
      words = state[:attempts].filter_map { |item| item[:word] if item[:player] == player }
      entry = {"attempts" => result[:attempts], "at" => state[:started_ms],
        "words" => KrowaAttemptHistory.words(words, count: result[:attempts], solution: word, solved: true)}
      changes["gallery"] = @data["gallery"].merge(word => entry)
    end

    def dictionary_additions(replay)
      own_entries = replay.history.each_with_object({}) do |entry, ids|
        ids[entry.event_id.to_i] = true if entry.kind == :dictionary && entry.actor.to_s.casecmp(@user).zero?
      end
      return [] if own_entries.empty?
      events = replay.accepted_events
      # Old versions hashed the whole event with the CURRENT commitment,
      # including commitments of later rerolls. Recognize those old markers
      # without dropping them or undoing a deliberate removal during migration.
      legacy_commitments = [nil, replay.state[:commitment]] + events.filter_map do |event|
        event["value"] if event["action"] == "krowa_commit"
      end
      legacy_commitments.uniq!
      commitment = nil
      events.filter_map do |event|
        commitment = event["value"] if event["action"] == "krowa_commit"
        id = (event["__id"] || event["id"]).to_i
        next unless event["action"] == "krowa_vocab" && own_entries[id]

        # The originating round isolates sessions. Wall-clock reconciliation
        # and later rounds must not turn the same addition into a new one.
        origin = [commitment, id, event["actor"].to_s.downcase, event["action"], event["value"]]
        identity = "v2:#{Digest::SHA256.hexdigest(JSON.generate(origin))}"
        next if @data["dictionary_events"][identity]
        processed = legacy_commitments.any? do |previous|
          @data["dictionary_events"][Digest::SHA256.hexdigest(JSON.generate([previous, event]))]
        end
        [event["value"], identity, processed]
      end
    end
  end
end
