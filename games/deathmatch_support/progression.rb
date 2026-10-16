require_relative '../../lib/deathmatch/reward_event'

module GameRoomGames
  module DeathmatchProgression
    def activity_value(replay, minute, seats, private_table:)
      value = "#{minute}:#{seats.uniq.sum { |seat| 1 << seat }}:#{private_table ? 1 : 0}:#{activity_roster(replay)}"
      value if activity_valid?(replay.state, replay.players, value)
    end

    def activity_roster(replay)
      Digest::SHA256.hexdigest(JSON.generate([replay.players.map(&:downcase), replay.state[:active],
        replay.state[:seat_revision], replay.state[:score_reset_revision]]))[0, 12]
    end

    private

    def reward_round_eligible?(state, players)
      present = players.each_index.select { |seat| active_seat?(state, seat) }
      present.length >= 2 && present.none? { |seat| GameRoomParticipants.bot?(players[seat]) }
    end

    def record_completed_round(state, players, token)
      receipt = state[:last_reward_receipt]
      return unless receipt && state[:reward_round_eligible] && reward_round_eligible?(state, players)
      policy = GameRoomDeathmatch::Progression
      present = players.each_index.select { |seat| active_seat?(state, seat) }
      present.each do |seat|
        account = players[seat].downcase
        state[:rewards] << {'event_key' => policy.event_key(state[:reward_match], "round:#{token}", account, 'round'),
          'account' => account, 'day' => receipt['day'], 'season' => policy.season(receipt['day']), 'kind' => 'round',
          'payload' => JSON.generate(base: 0, private: receipt['private'], bots: false, humans: present.length, mode: state[:options]['mode'])}
      end
    end

    def activity_valid?(state, players, value)
      return false unless value.is_a?(String) && value.match?(/\A[1-9][0-9]{0,9}:[1-9][0-9]{0,2}:[01]:[0-9a-f]{12}\z/)
      return false unless value.split(':').last == activity_roster(Replay.new(players: players, state: state))
      minute, mask = value.split(':').map(&:to_i)
      return false unless minute.between?(26_297_280, 4_223_371_679) # 2020 through 9999, UTC minutes.
      return false unless minute > state.fetch(:activity_minute, 0) && mask < (1 << players.length)
      players.each_index.all? { |seat| mask[seat].zero? || active_seat?(state, seat) && !GameRoomParticipants.bot?(players[seat]) }
    end

    def apply_activity(state, players, value)
      minute, mask, private_room = value.split(':').map(&:to_i)
      state[:activity_minute] = minute
      present = players.each_index.select { |seat| active_seat?(state, seat) }
      return if present.any? { |seat| GameRoomParticipants.bot?(players[seat]) } || present.length < 2
      policy = GameRoomDeathmatch::Progression
      day = policy.day(minute * 60)
      present.each do |seat|
        next if mask[seat].zero?
        account = players[seat].downcase
        state[:rewards] << {'event_key' => policy.event_key(state[:reward_match], "active:#{minute}", account, 'active'),
          'account' => account, 'day' => day, 'season' => policy.season(day), 'kind' => 'active',
          'payload' => JSON.generate(base: policy::SCALE, private: private_room == 1, bots: false, humans: present.length)}
      end
    end
  end
end
