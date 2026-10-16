require_relative '../../lib/deathmatch/hill'

module GameRoomGames
  module DeathmatchHill
    using GameRoomLocalization::Translations

    def hill?(state)
      state[:options]['mode'] == 'hill'
    end

    def hill_value(replay, scores, day: nil, private_table: false)
      value = "#{activity_roster(replay)}:#{scores.join(',')}"
      value += "|#{day}:#{private_table ? 1 : 0}" if day
      value if hill_valid?(replay.state, replay.players, value)
    end

    private

    def hill_valid?(state, players, value)
      return false unless hill?(state) && value.is_a?(String) && value.bytesize <= 64
      return false unless value.match?(/\A[0-9a-f]{12}:[0-9]{1,3}(?:,[0-9]{1,3}){1,7}(?:\|\d{4}-\d{2}-\d{2}:[01])?\z/)
      points, receipt = value.split('|', 2)
      return false if receipt && !valid_hill_day?(receipt.split(':').first)
      roster, encoded = points.split(':', 2)
      return false unless roster == activity_roster(Replay.new(players: players, state: state))
      scores = encoded.split(',').map(&:to_i)
      previous = state[:hill_scores]
      return false unless scores.length == players.length && scores != previous
      scores.each_index.all? do |seat|
        scores[seat].between?(previous[seat], GameRoomDeathmatch::Hill::LIMIT) &&
          (scores[seat] == previous[seat] || active_seat?(state, seat))
      end
    end

    def apply_hill(state, players, value, event_id, history)
      points, receipt = value.split('|', 2)
      roster, encoded = points.split(':', 2)
      scores = encoded.split(',').map(&:to_i)
      apply_hill_rewards(state, players, scores, roster, receipt, event_id)
      if receipt
        day, private_room = receipt.split(':')
        state[:last_reward_receipt] = {'day' => day, 'private' => private_room == '1'}
      end
      state[:hill_scores] = scores
      seat = state[:hill_scores].index(GameRoomDeathmatch::Hill::LIMIT)
      return unless seat
      winner = players[seat]
      history << result_history(event_id: event_id, winner: winner)
      winner
    end

    def valid_hill_day?(day)
      date = Date.iso8601(day)
      date >= GameRoomDeathmatch::RewardEvent::EPOCH && date.year <= 9999
    rescue ArgumentError
      false
    end

    def apply_hill_rewards(state, players, scores, roster, receipt, event_id)
      day, private_room = receipt.to_s.split(':')
      present = players.each_index.select { |seat| active_seat?(state, seat) }
      eligible = receipt && present.length >= 2 && present.none? { |seat| GameRoomParticipants.bot?(players[seat]) }
      identity = [roster, day, eligible == true]
      if state[:hill_xp_identity] != identity
        state[:hill_xp_identity] = identity
        state[:hill_xp_seconds] = Array.new(players.length, 0)
      end
      return unless eligible
      policy = GameRoomDeathmatch::Progression
      scores.each_index do |seat|
        seconds = state[:hill_xp_seconds][seat] + scores[seat] - state[:hill_scores][seat]
        rewards, state[:hill_xp_seconds][seat] = seconds.divmod(10)
        rewards.times do |number|
          account = players[seat].downcase
          state[:rewards] << {'event_key' => policy.event_key(state[:reward_match], "hill:#{event_id}:#{number}", account, 'objective'),
            'account' => account, 'day' => day, 'season' => policy.season(day), 'kind' => 'objective',
            'payload' => JSON.generate(base: policy::SCALE, private: private_room == '1', bots: false, humans: present.length)}
        end
      end
    end
  end
end
