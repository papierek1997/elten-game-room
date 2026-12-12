require_relative 'league_plan'
require_relative 'group_plan'
require_relative 'tournament_timing'
require_relative '../game_room_localization'

module GameRoomTournaments
  # Validate the advertised capacity before anybody registers, using the same
  # pure planners as the real schedule. Never truncate an accepted tournament.
  module ServerCapacity
    using GameRoomLocalization::Translations
    MAX_MATCHES = 256
    MAX_PHASES = 256
    PREFLIGHT_KEY = '00000000-0000-4000-8000-000000000000'.freeze # SecureRandom.uuid on publication
    AMENDMENT_BYTES = 2048
    FIELD_BYTES = { 'title' => 1024, 'rules' => 2048, 'settings_json' => 2048, 'schedule_json' => 2048 }.freeze
    module_function

    def validate_content!(row, registry:)
      validate!(registry: registry, game_id: row.fetch('game'), settings: JSON.parse(row.fetch('settings_json')))
      if FIELD_BYTES.any? { |key, limit| row.fetch(key).bytesize > limit }
        raise Publication::Invalid, :server_trial_payload_limit
      end
      # Open/Close/Start carry the whole publication in one registration
      # column. Budget the encoded nested JSON, including manual timestamps.
      schedule = TournamentTiming.schedule(row)
      schedule['starts_at'] = Publication::MAX_INTEGER
      schedule['deadline_at'] = Publication::MAX_INTEGER unless TournamentTiming.optional?(row)
      largest = row.merge('schema_version' => 2, 'schedule_json' => JSON.generate(schedule),
        'registration_opens_at' => Publication::MAX_INTEGER, 'registration_closes_at' => Publication::MAX_INTEGER)
      validate_amendment!(JSON.generate(largest))
    end

    def validate_amendment!(payload)
      raise Publication::Invalid, :server_trial_payload_limit if payload.bytesize > AMENDMENT_BYTES

      true
    end

    def rejection_message(error)
      return unless error.is_a?(Publication::Invalid)
      case error.code
      when :non_competing_player, :tournament_point_limit then publication_message(error.code)
      when :server_trial_payload_limit
        _("Tournament fields are limited to 2048 bytes. Shorten the rules or settings. Nothing was sent.")
      when :server_phase_capacity
        _("This tournament would need more than 256 phases. Reduce the number of wins required.")
      when :phase_read_limit
        _("The tournament has reached the phase history limit.")
      when :server_match_capacity
        _("These settings would create more than 256 matches in one phase. Reduce the participant limit, choose groups or use rotating compositions. Nothing was sent.")
      when :invalid_participant_limit
        _("The participant limit must be at least %{minimum} for this match size.") % error.details if error.details[:minimum]
      end
    end

    # Public registration assembles pairs. The separate local planner can
    # support larger fixed teams; generic game capabilities stay unchanged.
    def supported_player_counts(game:, options:)
      game.tournament_capabilities(options: options).fetch(:player_counts).select do |count|
        [0, 2].include?(game.team_size(options, player_count: count))
      end.freeze
    end

    def publication_message(problem)
      return _("Choose a point limit for tournament matches. Unlimited games have no winner.") if problem == :tournament_point_limit
      _("Choose a mode in which at least two players compete and every player can win.")
    end

    def publication_problem(game:, options:, player_count:, previous: nil)
      problem = game.tournament_publication_problem(player_count: player_count, options: options)
      return unless problem
      return problem unless previous && previous['game'] == game.id
      original = JSON.parse(previous.fetch('settings_json'))
      problem unless original['players_per_match'] == player_count && original['game_options'] == options
    end

    def validate_publication_mode!(row, registry:, previous: nil)
      settings = JSON.parse(row.fetch('settings_json'))
      problem = publication_problem(game: registry.build(row.fetch('game')),
        options: settings.fetch('game_options'), player_count: settings.fetch('players_per_match'), previous: previous)
      raise Publication::Invalid, problem if problem
    end

    # The initial round-robin form uses all combinations, with no return legs.
    # Suggest a publishable field without changing an organizer's explicit limit.
    def default_participant_limit(game:, options:, seats:)
      unit = game.team_size(options, player_count: seats) == 2 ? 2 : 1
      16.step(seats, -unit) do |people|
        begin
          LeaguePlan.match_count(participant_count: people / unit, players_per_match: seats / unit,
            pairing: 'all_combinations', rematch: false, limit: MAX_MATCHES)
          return people
        rescue LeaguePlan::Invalid => error
          raise unless error.code == :too_many_matches
        end
      end
      seats
    end

    def validate_match_size!(registry:, game_id:, settings:)
      game = registry.build(game_id)
      unless game && supported_player_counts(game: game, options: settings.fetch('game_options')).include?(settings.fetch('players_per_match'))
        raise Publication::Invalid, :invalid_players_per_match
      end
      true
    end

    def validate!(registry:, game_id:, settings:)
      validate_match_size!(registry: registry, game_id: game_id, settings: settings)
      people = settings.fetch('participant_limit', 128)
      seats = settings.fetch('players_per_match')
      team = registry.build(game_id).team_size(settings.fetch('game_options'), player_count: seats) == 2
      units = team ? people / 2 : people
      per_match = team ? seats / 2 : seats
      raise Publication::Invalid.new(:invalid_participant_limit, minimum: seats) if units < per_match
      count = case settings.fetch('format')
      when 'round_robin'
        LeaguePlan.match_count(participant_count: units, players_per_match: per_match,
          pairing: settings.fetch('pairing'), rematch: settings.fetch('rematch'), limit: MAX_MATCHES)
      when 'groups_knockout'
        group_settings = settings
        if Publication::ADVANCEMENT_SETTINGS.none? { |key| settings[key] }
          group_settings = settings.merge('group_advancement' => GroupAdvancement::AUTOMATIC)
        end
        # Match the real candidates: an automatic two-unit final is valid,
        # but three units must pass the real group planner, not a guessed
        # knockout count. A smaller actual roster need not be plannable just
        # because the advertised maximum was accepted at publication time.
        if units == 2 && GroupAdvancement.automatic?(group_settings['group_advancement'])
          1
        else
          GroupPlan.match_count(participant_count: units, players_per_match: per_match, limit: MAX_MATCHES,
            pairing: group_settings.fetch('pairing'), rematch: group_settings.fetch('rematch'),
            group_count: group_settings['group_count'], places_per_group: group_settings['places_per_group'],
            advancement: group_settings['group_advancement'])
        end
      when 'knockout' then units
      else raise Publication::Invalid, :unsupported_format
      end
      raise Publication::Invalid, :server_match_capacity if count > MAX_MATCHES
      validate_series_length!(group_settings, units) if group_settings && units > 2 && per_match == 2
      true
    rescue LeaguePlan::Invalid => error
      raise Publication::Invalid, error.code.to_s.include?('too_many') ? :server_match_capacity : error.code
    end

    # One group phase, then each pairing in a win series plays once per
    # phase. A normal return leg is in the same phase. Draws and tiebreaks
    # are not predictable; the store checks the actual history before writing.
    def validate_series_length!(settings, units)
      return unless settings['knockout_wins_to'] || settings['final_wins_to']
      policy = settings['group_advancement']
      qualified = if GroupAdvancement.automatic?(policy)
        GroupAdvancement.target(units, policy: policy)
      else
        settings.fetch('group_count') * settings.fetch('places_per_group')
      end
      before_final = (qualified - 1).bit_length - 1
      phases = 1 + before_final * (settings['knockout_wins_to'] || 1) + (settings['final_wins_to'] || 1)
      raise Publication::Invalid, :server_phase_capacity if phases > MAX_PHASES
    end
  end
end
