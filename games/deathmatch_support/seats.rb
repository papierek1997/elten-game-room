module GameRoomGames
  using GameRoomLocalization::Translations
  module DeathmatchSeats
    def replay(session, events, repository)
      unless session.key?('__deathmatch_resets')
        previous = session.fetch('__initial_players', repository.players_for(session))
        humans = previous.map { |name| name unless GameRoomParticipants.bot?(name) }
        resets = {}
        session.fetch('__seat_changes', []).each do |change|
          change['players'].each_with_index do |name, seat|
            next if same_user?(name, previous[seat])
            unless GameRoomParticipants.bot?(name)
              if GameRoomParticipants.bot?(previous[seat]) && !same_user?(name, humans[seat])
                resets["#{change['id']}:#{seat}"] = [change['id'], seat]
              end
              humans[seat] = name
            end
          end
          previous = change['players']
        end
        session = session.merge('__deathmatch_resets' => resets, '__deathmatch_previous_humans' => humans)
      end
      super
    end

    def unlimited?(state)
      state[:options]['mode'] == 'deathmatch' && state[:options]['frag_limit'] == 0
    end

    def join_choice(replay, viewer)
      return nil if replay.state[:tournament_match]
      return nil if replay.finished? || !valid_roster?(replay.players) || active_player_index(replay, viewer)
      return nil unless valid_human?(viewer)
      reclaimed = replay.players.each_index.find do |seat|
        (!active_seat?(replay.state, seat) || GameRoomParticipants.bot?(replay.players[seat])) &&
          same_user?(replay.state[:previous_humans]&.[](seat), viewer)
      end
      return reclaimed if reclaimed
      free = replay.players.each_index.find { |seat| !active_seat?(replay.state, seat) }
      return free if free
      return :append if replay.players.length < maximum_players
      replay.players.index { |name| GameRoomParticipants.bot?(name) } if unlimited?(replay.state)
    end

    def active_seat?(state, seat)
      !state[:active] || state[:active][seat] == true
    end

    def active_player_index(replay, player)
      replay.players.each_index.find { |seat| active_seat?(replay.state, seat) && same_user?(replay.players[seat], player) }
    end

    def participant_replacement_error(replay, player:, replacement: nil)
      return _('Tournament players cannot be replaced.') if replay&.state&.[](:tournament_match)
      return _('In Deathmatch, players who leave are handled automatically.') if replacement.nil?
      if replay && (!active_player_index(replay, player) || replay.state[:seat_revision].to_i > 0)
        return _('Use Join game to enter this match.')
      end
      super
    end

    def departure_action(replay, members)
      return nil if replay.state[:tournament_match]
      return nil unless members.is_a?(Array)
      humans = replay.players.each_index.select do |seat|
        active_seat?(replay.state, seat) && !GameRoomParticipants.bot?(replay.players[seat])
      end
      seat = humans.find { |index| !GameRoomParticipants.includes?(members, replay.players[index]) }
      return nil unless seat
      {'kind' => 'command', 'action' => humans.length == 2 ? 'dm_bot' : 'dm_leave',
        'seat' => "#{replay.state[:seat_revision]}:#{seat}:#{replay.players[seat]}"}
    end

    def join_value(replay, player)
      seat = join_choice(replay, player)
      return nil unless seat
      JSON.generate([replay.state[:seat_revision], seat == :append ? replay.players.length : seat, player])
    end

    def apply_seat_event(state, players, event, event_id, history)
      return false if state[:tournament_match]
      action, value = event.values_at('action', 'value')
      if action == 'dm_join'
        return false unless apply_join(state, players, value, event_id)
        player = players[state[:joined_seat]]
        text = _('%{player} joined the match.') % {player: participant_name(player)}
      else
        revision, index, name = value.to_s.split(':', 3)
        return false unless revision == state[:seat_revision].to_s && index&.match?(/\A[0-7]\z/)
        seat = index.to_i
        return false unless players[seat] == name && active_seat?(state, seat) && valid_human?(name)
        humans = players.each_index.count { |i| active_seat?(state, i) && !GameRoomParticipants.bot?(players[i]) }
        return false unless (action == 'dm_bot') == (humans == 2)
        state[:previous_humans][seat] = name
        if action == 'dm_bot'
          number = players.map { |person| GameRoomParticipants.bot_number(person).to_i }.max + 1
          players[seat] = GameRoomParticipants.bot_id(state[:table_id], number)
          reset_profession(state, players, seat, event_id)
          text = _('%{player} left. A computer took their place.') % {player: participant_name(name)}
        else
          state[:active][seat] = false
          clear_seat_score(state, seat)
          text = _('%{player} left the match.') % {player: participant_name(name)}
        end
      end
      state[:seat_revision] = event_id
      history << HistoryEntry.new(key: "seat:#{event_id}", event_id: event_id, actor: player, kind: :move, text: text)
      true
    end

    def apply_join(state, players, value, event_id)
      replay = Replay.new(players: players, state: state)
      if value.to_s.start_with?('[')
        data = decode_join(value)
        return false unless data.is_a?(Array) && data.length == 3 && data[0].is_a?(Integer) && data[0] == state[:seat_revision]
        _, seat, name = data
        return false unless seat.is_a?(Integer)
        choice = join_choice(replay, name)
        return false unless choice && seat == (choice == :append ? players.length : choice)
      else
        name, seat = value, players.length
        return false unless join_allowed?(players, name)
      end
      fresh = seat == players.length
      state[:active][seat] = false
      if state[:teams]
        counts = [0, 1].map { |team| players.each_index.count { |i| active_seat?(state, i) && state[:teams][i] == team } }
        state[:teams][seat] = counts[0] <= counts[1] ? 0 : 1
      end
      players[seat] = name
      state[:active][seat] = true
      state[:previous_humans][seat] = name
      state[:joined_seat] = seat
      reset_profession(state, players, seat, event_id)
      clear_seat_score(state, seat)
      state[:score_resets]["#{event_id}:#{seat}"] = [event_id, seat] unless fresh
      true
    end

    def decode_join(value)
      JSON.parse(value)
    rescue JSON::ParserError
      nil
    end

    def clear_seat_score(state, seat)
      state[:scores][seat] = state[:deaths][seat] = 0
      state[:hill_scores][seat] = 0 if state[:hill_scores]
      if lms?(state)
        state[:lives][seat] = state[:round_scores][seat] = 0
        state[:round_players][seat] = false
      end
    end

    def pending_score_reset(state, before: Float::INFINITY)
      state.fetch(:score_resets, {}).find { |_key, (id, _seat)| id < before }&.first
    end
  end
end
