# encoding: UTF-8
require_relative 'base'
require_relative '../lib/deathmatch/maps'
require_relative 'deathmatch_support/rounds'
require_relative 'deathmatch_support/seats'
require_relative 'deathmatch_support/professions'
require_relative 'deathmatch_support/computers'
require_relative 'deathmatch_support/custom_maps'
require_relative 'deathmatch_support/progression'
require_relative 'deathmatch_support/hill'
require_relative 'deathmatch_support/tournaments'
require_relative '../lib/deathmatch/profession_spec'
require_relative '../lib/deathmatch/reward_event'
require_relative '../lib/deathmatch/test_match'

module GameRoomGames
  using GameRoomLocalization::Translations
  class Deathmatch < Base
    def id; 'deathmatch'; end
    def name; _('Deathmatch'); end
    def short_description
      _('Locate opponents by sound and fight in the arena on your own or with a team.')
    end

    def maximum_players; 8; end
    def supports_bots?; true; end
    def supports_bot_move_delay?; false; end
    def background_client?; true; end
    def audio_game?; true; end
    def supports_saved_games?; false; end
    def tournament_execution_kind; :realtime; end

    include DeathmatchTournaments

    def personal_settings_label; _('Deathmatch settings'); end
    def personal_settings_action; :show_deathmatch_settings; end
    def shortcut_features; []; end
    def table_join_error(options, viewer:, owner:)
      key = GameRoomDeathmatch::TestMatch::KEY
      _('Invalid developer test profile.') if options.key?(key) && !GameRoomDeathmatch::TestMatch.valid?(options[key])
    end

    def build_start_guard(program, user:, **_services)
      GameRoomDeathmatch::TestMatch::StartGuard.new(program, account: user)
    end

    def table_options_after_edit(previous, edited)
      result = super
      key = GameRoomDeathmatch::TestMatch::KEY
      result = result.reject { |name, _| name == key }
      previous.key?(key) ? result.merge(key => previous[key].dup) : result
    end

    def client_start_error(session)
      options = options_from_json(session['options'])
      options_error(options)
    end

    def _(source); GameRoomContent.utf8(super(source)); end
    def participant_name(player); GameRoomContent.utf8(super(player)); end

    def build_client(program, **services)
      require_relative '../lib/deathmatch/client'
      GameRoomDeathmatch::Client.new(program, self, transport: services[:transport])
    end

    def option_definitions
      [
        OptionDefinition.new(key: 'mode', label: _('Game mode'), kind: :choice, default: 'deathmatch',
          choices: [OptionChoice.new(value: 'deathmatch', label: _('Deathmatch')),
            OptionChoice.new(value: 'team', label: _('Team deathmatch')),
            OptionChoice.new(value: 'lms', label: _('Last Man Standing')),
            OptionChoice.new(value: 'hill', label: _('King of the Hill'))]),
        OptionDefinition.new(key: 'map', label: _('Map'), kind: :choice, default: 'rtr_arena',
          choices: map_choices),
        OptionDefinition.new(key: 'frag_limit', label: _('Frags to win'), kind: :choice, default: 10,
          visible_if: {'mode' => 'deathmatch'},
          choices: [10, 20, 50, 100].map { |count| OptionChoice.new(value: count, label: count.to_s) } +
            [OptionChoice.new(value: 0, label: _('No limit, anyone can join a match in progress'))]),
        OptionDefinition.new(key: 'team_frag_limit', label: _('Team frags to win'), kind: :choice, default: 10,
          visible_if: {'mode' => 'team'}, choices: [5, 10, 20].map { |count| OptionChoice.new(value: count, label: count.to_s) }),
        OptionDefinition.new(key: 'round_limit', label: _('Rounds to win'), kind: :choice, default: 10,
          visible_if: {'mode' => 'lms'}, choices: [5, 10, 20].map { |count| OptionChoice.new(value: count, label: count.to_s) })
      ]
    end

    def notification_option_keys(options)
      limit = {'deathmatch' => 'frag_limit', 'team' => 'team_frag_limit', 'lms' => 'round_limit'}[options['mode']]
      ['mode', 'map', limit].compact
    end

    include PublicHistoryAnnouncements
    include DeathmatchRounds
    include DeathmatchProfessions
    include DeathmatchComputers
    include DeathmatchProgression
    include DeathmatchHill
    prepend DeathmatchSeats
    prepend DeathmatchCustomMaps

    def normalize_options(values)
      source = values.is_a?(Hash) ? values.transform_keys(&:to_s) : {}
      if source['mode'].to_s == 'team' && !source.key?('team_frag_limit') && source.key?('frag_limit')
        source = source.merge('team_frag_limit' => source['frag_limit'])
      end
      result = super(source)
      if result['mode'] == 'hill'
        result['map'] = GameRoomDeathmatch::Hill::MAP_ID
      elsif result['map'] == GameRoomDeathmatch::Hill::MAP_ID
        result['map'] = 'rtr_arena'
      end
      result['map'] = source['map'] if result['mode'] != 'hill' && GameRoomDeathmatch::MapCatalog::REMOVED.include?(source['map'])
      result['deathmatch_professions'] = 1 if source['deathmatch_professions'] == 1
      test_key = GameRoomDeathmatch::TestMatch::KEY
      result[test_key] = source[test_key] if source.key?(test_key)
      if source.key?('deathmatch_bot_levels')
        result['deathmatch_bot_levels'] = GameRoomDeathmatch::BotLevels.normalize(source['deathmatch_bot_levels'])
      end
      result
    end

    def effective_option_definitions(selected = {})
      definitions = super
      map = definitions.find { |item| item.key == 'map' }
      if selected['mode'] == 'hill'
        map.choices = map.choices.select { |choice| choice.value == GameRoomDeathmatch::Hill::MAP_ID }
        map.default = GameRoomDeathmatch::Hill::MAP_ID
      else
        map.choices = map.choices.reject { |choice| choice.value == GameRoomDeathmatch::Hill::MAP_ID }
      end
      definitions
    end

    def admission_counts_bots?(options)
      !unlimited?(options: normalize_options(options))
    end

    def initial_replay_state(session, players, owner)
      state = { options: options_from_json(session['options']), owner: owner, action_actor: players.first,
        scores: Array.new(players.length, 0), deaths: Array.new(players.length, 0), kill_sequence: 0,
        active: Array.new(players.length, true), seat_revision: 0, seat_resets: {}, table_id: session['table_id'].to_i,
        rewards: [], reward_match: Digest::SHA256.hexdigest("GameRoom:deathmatch:#{session['table_id']}:#{session['__id']}")[0, 24] }
      state[:teams] = match_teams(state[:options], players)
      state[:tournament_match] = session.key?('__tournament_match')
      state[:score_resets] = session.fetch('__deathmatch_resets', {}).dup
      state[:previous_humans] = session.fetch('__deathmatch_previous_humans', players).dup
      initial_professions(state, players)
      state[:hill_scores] = Array.new(players.length, 0) if hill?(state)
      state[:reward_round_eligible] = reward_round_eligible?(state, players)
      state.merge!(initial_round_state(players.length)) if lms?(state)
      state
    end
    private :initial_replay_state

    def replay(session, events, repository)
      players = repository.players_for(session).dup
      owner = session['__insertion_user'].to_s
      owner = session['player_one'].to_s if owner.empty?
      owner = players.first.to_s if owner.empty?
      state = initial_replay_state(session, players, owner)
      accepted = []
      history = [starting_history(players)]
      history.first.text += ' ' + (_('Round %{round} started. Everyone has 3 lives.') % {round: 1}) if lms?(state)
      winner = nil
      events.each do |event|
        break if winner
        author = event['__insertion_user'] || repository.actor_of(event, session)
        next unless valid_roster?(players) && same_user?(author, event['__authority_user'] || owner)
        value = event['value']
        event_id = repository.event_id(event)
        case event['action']
        when 'dm_hill'
          next if pending_score_reset(state, before: event_id)
          next unless hill_valid?(state, players, value)
          winner = apply_hill(state, players, value, event_id, history)
          accepted << event
        when 'dm_profession'
          next if pending_score_reset(state, before: event_id)
          accepted << event if apply_profession(state, players, value, event_id, history)
        when 'dm_join', 'dm_leave', 'dm_bot'
          next if pending_score_reset(state, before: event_id)
          next unless apply_seat_event(state, players, event, event_id, history)
          state[:reward_round_eligible] &&= reward_round_eligible?(state, players)
          accepted << event
        when 'dm_kill'
          next unless valid_kill?(state, value, players.length) && reward_kill_valid?(state, value, players)
          next if pending_score_reset(state, before: event_id)
          accepted << event
          state[:rewards].concat(GameRoomDeathmatch::RewardEvent.rows(state[:reward_match], value, players: players))
          state[:last_reward_receipt] = GameRoomDeathmatch::RewardEvent.decode(value)[3]
          winner = apply_kill(state, players, value, event_id, history)
        when 'dm_activity'
          next if pending_score_reset(state, before: event_id)
          next unless activity_valid?(state, players, value)
          apply_activity(state, players, value)
          accepted << event
        when 'dm_score_reset'
          next unless value && value == pending_score_reset(state, before: event_id)
          _, seat = state[:score_resets].delete(value)
          clear_seat_score(state, seat)
          reset_profession(state, players, seat, value)
          state[:seat_resets][seat] = value
          state[:score_reset_revision] = value
          accepted << event
          history << HistoryEntry.new(key: "reset:#{event_id}", event_id: event_id, kind: :move,
            text: _('%{player} entered the match with a fresh score.') % {player: participant_name(players[seat])})
        when 'dm_round_end', 'dm_round_start'
          next if pending_score_reset(state, before: event_id)
          next unless round_transition_allowed?(state, event['action'], value)
          accepted << event
          winner = apply_round_transition(state, players, event['action'], event_id, history)
          if event['action'] == 'dm_round_end'
            record_completed_round(state, players, state[:round])
          else
            state[:last_reward_receipt] = nil
            state[:reward_round_eligible] = reward_round_eligible?(state, players)
          end
        end
        record_completed_round(state, players, 'match') if winner && !lms?(state)
      end
      if state[:options].key?(GameRoomDeathmatch::TestMatch::KEY)
        state[:rewards].each { |row| row['developer_test'] = true }
        history.first.text += ' ' + _('Developer test match. No real XP is awarded.')
      end
      state[:owner] = session['__table_owner'] || owner
      Replay.new(board: nil, players: players, current_player: nil, winner: winner, draw: false,
        accepted_events: accepted, history: history, state: state)
    end

    def action_for(selection, replay, actor, context: nil)
      return [:finished, nil] if replay.finished?
      return [:invalid, nil] unless valid_roster?(replay.players) && owner_authority?(replay, actor, context)
      return [:invalid, nil] unless selection.is_a?(Hash) && selection['kind'] == 'command'
      case selection['action']
      when 'dm_hill'
        value = selection['hill']
        if !pending_score_reset(replay.state) && value == context.local_data&.[]('deathmatch_hill') &&
            hill_valid?(replay.state, replay.players, value)
          return [:ok, event_plan('dm_hill', value)]
        end
      when 'dm_activity'
        value = selection['activity']
        if !pending_score_reset(replay.state) && value == context.local_data&.[]('deathmatch_activity') &&
            activity_valid?(replay.state, replay.players, value)
          return [:ok, event_plan('dm_activity', value)]
        end
      when 'dm_profession'
        value = selection['profession']
        if !pending_score_reset(replay.state) && value == context.local_data&.[]('deathmatch_profession') &&
            profession_event_valid?(replay.state, replay.players, value)
          return [:ok, event_plan('dm_profession', value)]
        end
      when 'dm_score_reset'
        value = selection['reset']
        return [:ok, event_plan('dm_score_reset', value)] if value && value == pending_score_reset(replay.state)
      when 'dm_join'
        player = selection['player']
        if player == context.local_data&.[]('deathmatch_join') && !pending_score_reset(replay.state) && (value = join_value(replay, player))
          return [:ok, event_plan('dm_join', value)]
        end
      when 'dm_leave', 'dm_bot'
        expected = departure_action(replay, context.local_data&.[]('deathmatch_members'))
        if selection == expected && !pending_score_reset(replay.state)
          return [:ok, event_plan(selection['action'], selection['seat'])]
        end
      when 'dm_kill'
        kill = selection['kill']
        return [:invalid, nil] if pending_score_reset(replay.state)
        if kill == context.local_data&.[]('deathmatch_kill') && valid_kill?(replay.state, kill, replay.players.length) &&
            reward_kill_valid?(replay.state, kill, replay.players)
          return [:ok, event_plan('dm_kill', kill)]
        end
      when 'dm_round_end', 'dm_round_start'
        action, value = selection.values_at('action', 'round')
        if value == context.local_data&.[](action.sub('dm_', 'deathmatch_')) && round_transition_allowed?(replay.state, action, value)
          return [:ok, event_plan(action, value)]
        end
      end
      [:invalid, nil]
    end

    def automatic_action(replay, actor, context: nil)
      return nil if replay.finished? || !valid_roster?(replay.players) || !owner_authority?(replay, actor, context)
      reset = pending_score_reset(replay.state)
      return {'kind' => 'command', 'action' => 'dm_score_reset', 'reset' => reset} if reset
      profession = context.local_data&.[]('deathmatch_profession')
      if profession_event_valid?(replay.state, replay.players, profession)
        return {'kind' => 'command', 'action' => 'dm_profession', 'profession' => profession}
      end
      kill = context.local_data&.[]('deathmatch_kill')
      if valid_kill?(replay.state, kill, replay.players.length) && reward_kill_valid?(replay.state, kill, replay.players)
        return { 'kind' => 'command', 'action' => 'dm_kill', 'kill' => kill }
      end
      departure = departure_action(replay, context.local_data&.[]('deathmatch_members'))
      return departure if departure
      player = context.local_data&.[]('deathmatch_join')
      return { 'kind' => 'command', 'action' => 'dm_join', 'player' => player } if join_choice(replay, player)
      %w[dm_round_end dm_round_start].each do |action|
        value = context.local_data&.[](action.sub('dm_', 'deathmatch_'))
        return {'kind' => 'command', 'action' => action, 'round' => value} if round_transition_allowed?(replay.state, action, value)
      end
      activity = context.local_data&.[]('deathmatch_activity')
      if activity_valid?(replay.state, replay.players, activity)
        return {'kind' => 'command', 'action' => 'dm_activity', 'activity' => activity}
      end
      hill = context.local_data&.[]('deathmatch_hill')
      if hill_valid?(replay.state, replay.players, hill)
        return {'kind' => 'command', 'action' => 'dm_hill', 'hill' => hill}
      end
      nil
    end

    def automatic_action_due?(replay, actor, context: nil)
      automatic_action(replay, actor, context: context) != nil
    end

    def automatic_actor(replay, viewer, table_owner:)
      same_user?(viewer, table_owner) ? replay.state[:action_actor] : viewer
    end

    def team_size(options, player_count:)
      return 0 unless normalize_options(options)['mode'] == 'team' && player_count.to_i >= 2 && player_count.to_i.even?
      player_count.to_i / 2
    end

    def team_assignment(options, players:)
      assignment = super
      teams = match_teams(options, players)
      return assignment unless assignment && teams
      GameRoomTeams::Assignment.new(players: GameRoomParticipants.unique(players), team_size: assignment.team_size, seats: teams)
    rescue ArgumentError
      assignment
    end

    def match_teams(options, players)
      normalized = normalize_options(options)
      return nil unless normalized['mode'] == 'team'
      saved = normalized[GameRoomTeams::PLAYERS_KEY].to_a
      seats = normalized[GameRoomTeams::OPTION_KEY].to_a
      exact = saved.length == players.length && seats.length == saved.length && seats.all? { |team| [0, 1].include?(team) } &&
        seats.count(0) == seats.count(1) && players.all? { |player| saved.count { |candidate| GameRoomParticipants.same?(candidate, player) } == 1 }
      players.each_with_object([]) do |player, teams|
        index = exact && saved.index { |candidate| GameRoomParticipants.same?(candidate, player) }
        teams << (index ? seats[index] : (teams.count(0) <= teams.count(1) ? 0 : 1))
      end
    end

    def team_score(state, team)
      state[:scores].each_index.sum { |seat| active_seat?(state, seat) && state[:teams][seat] == team ? state[:scores][seat] : 0 }
    end

    def team_label(state, players, team)
      members = players.each_index.select { |seat| active_seat?(state, seat) && state[:teams][seat] == team }.map { |seat| participant_name(players[seat]) }
      _('Team %{team} (%{players})') % { team: team + 1, players: members.join(', ') }
    end

    def bot_reward(replay, actor)
      teams = replay.state[:teams]
      return super unless teams && replay.finished? && replay.winner.to_s.start_with?('team:')
      seat = player_index(replay.players, actor)
      return -1.0 if seat.nil?
      replay.winner.to_s == "team:#{teams[seat]}" ? 1.0 : -1.0
    end

    def result_text(replay)
      return super unless replay.winner.to_s.start_with?('team:') && replay.state[:teams]
      _('%{team} won the game.') % { team: team_label(replay.state, replay.players, replay.winner.to_s.delete_prefix('team:').to_i) }
    end

    def options_error(options, player_count: nil)
      if options.key?(GameRoomDeathmatch::TestMatch::KEY)
        return _('Invalid developer test settings. Create a new test table.') unless GameRoomDeathmatch::TestMatch.valid?(options[GameRoomDeathmatch::TestMatch::KEY])
      end
      _('Deathmatch requires from two to eight players.') if player_count != nil && !player_count.between?(2, 8)
    end

    def surface_spec(replay, viewer)
      values = {game_id: id, header: _('Deathmatch arena'),
        players: replay.players.map { |player| participant_name(player) }, viewer: active_player_index(replay, viewer), active: replay.state[:active],
        scores: replay.state[:scores], deaths: replay.state[:deaths], finished: replay.finished?, teams: replay.state[:teams], hill_scores: replay.state[:hill_scores],
        lives: replay.state[:lives], round_scores: replay.state[:round_scores], round: replay.state[:round],
        can_join: !join_choice(replay, viewer).nil?}
      return GameSurfaces::DeathmatchSpec.new(**values) unless replay.state[:options]['deathmatch_professions'] == 1
      GameRoomDeathmatch::ProfessionSpec.new(**values, professions: replay.state[:professions],
        profession_entries: replay.state[:profession_entries])
    end

    def custom_game_shortcuts(replay, viewer)
      shortcuts = [surface_shortcut(key: 'g', label: _('read experience and levels'), command: 'progression')]
      if active_player_index(replay, viewer) != nil
        shortcuts.concat([
          surface_shortcut(key: 'h', label: lms?(replay.state) ? _('read health and lives') : _('read health'), command: 'health'),
          surface_shortcut(key: 'x', label: _('read ammunition and magazines'), command: 'ammo'),
          surface_shortcut(key: 'x', modifiers: [:shift], label: _('read weapon name'), command: 'weapon'),
          surface_shortcut(key: 'b', label: _('read coordinates'), command: 'coordinates'),
          surface_shortcut(key: 'z', label: _('read facing direction'), command: 'facing'),
          surface_shortcut(key: 'v', label: _('read the nearest opponent\'s direction and distance'), command: 'targets')
        ])
      end
      shortcuts << surface_shortcut(key: 's', modifiers: [:shift],
        label: hill?(replay.state) ? _('read zone points') : lms?(replay.state) ? _('read rounds won and lives left') : _('read frags and deaths'), command: 'scores')
      if active_player_index(replay, viewer) != nil && replay.state[:teams]
        shortcuts << surface_shortcut(key: 'h', modifiers: [:shift], label: _('read team health'), command: 'team_health')
      else
        shortcuts << surface_shortcut(key: 'h', modifiers: [:shift], label: _('toggle 3D sound'), command: 'hrtf')
      end
      shortcuts
    end

    def participant_scores(replay)
      scores = hill?(replay.state) ? replay.state[:hill_scores] : lms?(replay.state) ? replay.state[:round_scores] : replay.state[:scores]
      replay.players.each_index.select { |seat| active_seat?(replay.state, seat) }.to_h { |seat| [replay.players[seat], scores[seat]] }
    end

    require_relative 'generated/rulebooks/deathmatch'

    def rule_sections
      generated_rule_sections
    end

    private

    def apply_kill(state, players, value, event_id, history)
      _, killer, victim = value.split(':').map(&:to_i)
      state[:scores][killer] += 1
      state[:deaths][victim] += 1
      state[:kill_sequence] += 1
      if lms?(state)
        history << lms_kill_history(state, players, killer, victim, event_id)
      elsif state[:teams]
        team = state[:teams][killer]
        score = team_score(state, team)
        history << HistoryEntry.new(key: "kill:#{event_id}", event_id: event_id, actor: players[killer], kind: :move,
          text: _('%{killer} defeated %{victim}. Team %{team} frags: %{score}.') % {
            killer: participant_name(players[killer]), victim: participant_name(players[victim]), team: team + 1, score: score })
        if score >= state[:options]['team_frag_limit']
          winner = "team:#{team}"
          history << HistoryEntry.new(key: "result:#{event_id}", event_id: event_id, actor: winner, kind: :result,
            text: _('%{team} won the game.') % { team: team_label(state, players, team) })
        end
      else
        history << HistoryEntry.new(key: "kill:#{event_id}", event_id: event_id, actor: players[killer], kind: :move,
          text: _('%{killer} defeated %{victim}. Frags: %{score}.') % {
            killer: participant_name(players[killer]), victim: participant_name(players[victim]), score: state[:scores][killer] })
        limit = state[:options]['frag_limit']
        if !hill?(state) && limit > 0 && state[:scores][killer] >= limit
          winner = players[killer]
          history << result_history(event_id: event_id, winner: winner)
        end
      end
      winner
    end

    def map_choices
      maps = GameRoomDeathmatch::Maps.selectable
      groups = maps.group_by { |map| map.name.downcase }
      fixed = GameRoomContent.utf8(_('%{map}, recommended for %{count} players'))
      interval = GameRoomContent.utf8(_('%{map}, recommended for %{min} to %{max} players'))
      maps.map do |map|
        name = GameRoomContent.utf8(map.id == GameRoomDeathmatch::Hill::MAP_ID ? _('Courtyard') : map.name)
        name = "#{name} (#{GameRoomContent.utf8(map.data[:source_file])})" if groups[map.name.downcase].length > 1
        range = GameRoomDeathmatch::Maps.recommendation(map.id)
        minimum, maximum = range.values_at(:min_players, :max_players)
        label = if minimum == maximum
          fixed % {map: name, count: minimum}
        else
          interval % {map: name, min: minimum, max: maximum}
        end
        OptionChoice.new(value: map.id, label: GameRoomContent.utf8(label))
      end
    end

    def kill_match(value, sequence, player_count)
      decoded = GameRoomDeathmatch::RewardEvent.decode(value)
      return nil unless decoded && decoded[0] == sequence + 1
      match = /\A#{sequence + 1}:([0-7]):([0-7])/.match(value)
      match if match && match[1] != match[2] && match[1].to_i < player_count && match[2].to_i < player_count
    end

    def reward_kill_valid?(state, value, players)
      GameRoomDeathmatch::RewardEvent.valid_for?(GameRoomDeathmatch::RewardEvent.decode(value), players, state[:active], state[:teams])
    end

    def join_allowed?(players, player)
      valid_human?(player) && players.length < maximum_players && !GameRoomParticipants.includes?(players, player)
    end

    def valid_human?(player)
      player.is_a?(String) && !player.empty? && player.length <= 64 && player == player.strip &&
        !/[[:cntrl:]]/.match?(player) && !GameRoomParticipants.bot?(player)
    end

    def valid_roster?(players)
      players.length.between?(minimum_players, maximum_players) && GameRoomParticipants.unique(players).length == players.length
    end

    def owner_authority?(replay, actor, context)
      context && same_user?(context.table_owner, replay.state[:owner]) &&
        (same_user?(actor, context.table_owner) || same_user?(actor, replay.state[:action_actor]))
    end
  end
end
