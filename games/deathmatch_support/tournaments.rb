module GameRoomGames
  module DeathmatchTournaments
    using GameRoomLocalization::Translations

    def tournament_capabilities(options: {})
      normalized = normalize_options(options)
      counts = super(options: normalized).fetch(:player_counts)
      counts = [] if unlimited?(options: normalized)
      # Public team tournaments currently enroll fixed pairs in every game.
      counts &= [4] if normalized['mode'] == 'team'
      {version: 1, player_counts: counts.freeze, execution: :realtime}.freeze
    end

    def prepare_tournament_options(program, options, existing: nil)
      if unlimited?(options: normalize_options(options))
        program.__send__(:alert, _('Choose a frag limit for a Deathmatch tournament.'))
        return nil
      end
      prepared = program.__send__(:prepare_deathmatch_tournament_options, options, existing: existing)
      # Bind the same options that the ordinary Start action will use. The
      # profession chooser is part of every new match, not a later option edit.
      prepared && new_game_options(prepared)
    end

    def tournament_publication_size_valid?(count, options:)
      tournament_capabilities(options: options).fetch(:player_counts).include?(count)
    end

    def tournament_entry_error(program, options, user:)
      result = build_start_guard(program, user: user).consume(options)
      result unless result == true
    end

    def tournament_extra_option_valid?(key, value, options:)
      case key
      when GameRoomDeathmatch::TestMatch::KEY
        GameRoomDeathmatch::TestMatch.valid?(value)
      when 'deathmatch_professions'
        value == 1
      when GameRoomSessionContent::OPTION_KEY
        return false unless GameRoomDeathmatch::CustomMaps.custom?(options['map'])
        GameRoomDeathmatch::CustomMaps.resolve(options)
        true
      else
        false
      end
    rescue GameRoomDeathmatch::CustomMaps::Error
      false
    end

    def tournament_scores(replay, options:)
      scores = participant_scores(replay)
      unless scores.keys.sort == replay.players.sort && scores.values.all? { |value| value.is_a?(Integer) && value >= 0 }
        raise Base::Tournaments::InvalidResult, 'Invalid Deathmatch scores'
      end
      assignment = prepared_team_assignment(options, players: replay.players)
      return scores unless assignment
      # Kills are counted per person, unlike games repeating a team's total.
      assignment.team_ids.to_h { |id| [id, assignment.members_for(id).sum { |name| scores.fetch(name) }] }
    end

    def tournament_result(replay, options: {})
      result = super
      scores = result.fetch(:scores)
      leaders = scores.keys.select { |key| scores[key] == scores.values.max }
      unless result[:winners].size == 1 && leaders == result[:winners] && !result[:draw]
        raise Base::Tournaments::InvalidResult, 'Conflicting Deathmatch winner and scores'
      end
      result
    end
  end
end
