require_relative 'test_match'

module GameRoomDeathmatch
  module TestMatchProgram
    using GameRoomLocalization::Translations

    def create_configured_table(game, configuration)
      if game.id == 'deathmatch'
        access = check_deathmatch_access
        return if access.nil?
        if (error = TestMatch.availability_error(access))
          alert(error)
          return
        end
        options = TestMatch.creation_options(configuration.fetch(:game_options), access: access, profile: deathmatch_test_profile)
        configuration = configuration.merge(game_options: options)
        if options.key?(TestMatch::KEY)
          alert(_('Deathmatch experience tables are not available to this client. You are creating a test table. No real XP will be awarded.'))
        end
      end
      super(game, configuration)
    end

    def game_join_allowed?(table)
      return false unless super
      deathmatch_table_access_allowed?(table)
    end

    def show_table_screen(row)
      return unless row.nil? || deathmatch_table_access_allowed?(row)
      super
    end

    def announce_joined_room(row)
      super
      if row['game'] == 'deathmatch' && game_definition('deathmatch').options_from_json(row['game_options']).key?(TestMatch::KEY)
        alert(_('This is a Deathmatch test table. Progress is simulated for this match; no real XP is awarded.'))
      end
    end

    private

    def prepare_deathmatch_tournament_options(options, existing: nil)
      if existing
        prepared = game_definition('deathmatch').table_options_after_edit(existing, options)
        allowed = deathmatch_table_access_allowed?('game' => 'deathmatch', 'game_options' => JSON.generate(prepared))
        return allowed ? prepared : nil
      end
      access = check_deathmatch_access
      return if access.nil?
      if (error = TestMatch.availability_error(access))
        alert(error)
        return nil
      end
      prepared = TestMatch.creation_options(options, access: access, profile: deathmatch_test_profile)
      if prepared.key?(TestMatch::KEY)
        alert(_('This is a Deathmatch test tournament. No real XP will be awarded.'))
      end
      prepared
    end

    def deathmatch_table_access_allowed?(table)
      return true unless table['game'] == 'deathmatch'
      options = game_definition('deathmatch').options_from_json(table['game_options'])
      access = if options.key?(TestMatch::KEY) && TestMatch.developer_tools?
        nil
      else
        checked = check_deathmatch_access
        return false if checked.nil?
        checked
      end
      error = TestMatch.access_error(options, access: access)
      alert(error) if error
      error.nil?
    end

    def check_deathmatch_access
      account = Session.name.to_s
      run_network_task(_('Checking Deathmatch experience access')) do
        ProgressionAccess.check(self, account: account)
      end
    end

    def deathmatch_test_profile
      TestMatch::DEFAULT_PROFILE
    end
  end
end
