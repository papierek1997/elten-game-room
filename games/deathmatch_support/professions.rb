require_relative '../../lib/deathmatch/professions'

module GameRoomGames
  using GameRoomLocalization::Translations
  module DeathmatchProfessions
    def new_game_options(values)
      super.merge('deathmatch_professions' => 1)
    end

    def profession_value(replay, seat, profession)
      return unless seat.is_a?(Integer) && seat.between?(0, replay.players.length - 1)
      return unless active_seat?(replay.state, seat) && replay.state[:professions][seat].nil?
      return unless GameRoomDeathmatch::Professions::IDS.include?(profession)
      JSON.generate([seat, replay.state[:profession_entries][seat], replay.players[seat], profession])
    end

    def profession_name(profession)
      {'soldier' => _('Soldier'), 'berserker' => _('Berserker'),
        'partisan' => _('Partisan'), 'mercenary' => _('Mercenary')}[profession] || _('Choosing a profession')
    end

    private

    def initial_professions(state, players)
      state[:professions] = players.map do |name|
        'soldier' if state[:options]['deathmatch_professions'] != 1 || GameRoomParticipants.bot?(name)
      end
      state[:profession_entries] = Array.new(players.length, 0)
    end

    def reset_profession(state, players, seat, token)
      state[:professions][seat] = if state[:options]['deathmatch_professions'] != 1 || GameRoomParticipants.bot?(players[seat])
        'soldier'
      end
      state[:profession_entries][seat] = token
    end

    def profession_event_valid?(state, players, value)
      return false unless value.is_a?(String) && value.bytesize <= 256 && state[:options]['deathmatch_professions'] == 1
      data = JSON.parse(value)
      return false unless data.is_a?(Array) && data.length == 4
      seat, token, name, profession = data
      seat.is_a?(Integer) && seat.between?(0, players.length - 1) && active_seat?(state, seat) &&
        token == state[:profession_entries][seat] && name == players[seat] && state[:professions][seat].nil? &&
        GameRoomDeathmatch::Professions::IDS.include?(profession)
    rescue JSON::ParserError
      false
    end

    def apply_profession(state, players, value, event_id, history)
      return false unless profession_event_valid?(state, players, value)
      seat, _, _, profession = JSON.parse(value)
      state[:professions][seat] = profession
      history << HistoryEntry.new(key: "profession:#{event_id}", event_id: event_id, actor: players[seat], kind: :move,
        text: _('%{player} chose %{profession}.') % {player: participant_name(players[seat]), profession: profession_name(profession)})
      true
    end
  end
end
