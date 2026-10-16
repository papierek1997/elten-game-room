require_relative 'configuration'
require_relative 'settings'

module GameRoomDeveloper
  module ProgramSettings
    using GameRoomLocalization::Translations

    def additional_deathmatch_settings_sections(settings)
      sections = super
      state = deathmatch_editable_test_state
      return sections unless state
      table = state.room.table.dup
      options = table['game_options'].to_s.dup.freeze
      session_id = state.session_id(@games)
      profile = state.game.options_from_json(options).fetch(GameRoomDeathmatch::TestMatch::KEY)
      sections + [SettingsSection.new(settings.merge(SETTINGS_KEY => profile),
        apply: ->(updated) { apply_deathmatch_test_profile(table, options, session_id, updated) })]
    end
    private

    def deathmatch_editable_test_state(table = nil)
      return unless @lobby
      table ||= @lobby.current_table_for(Session.name)
      return unless table && !table['tournament_match'] && table['game'] == 'deathmatch' && table['status'] != 'playing' &&
        GameRoomParticipants.same?(Session.name, @lobby.owner_of(table))
      state = load_room_state(table, title: _('Updating table'), force: true)
      return unless editable_table_state?(state) && !state.room.table['tournament_match'] && state.game.id == 'deathmatch' &&
        state.game.options_from_json(state.room.table['game_options']).key?(GameRoomDeathmatch::TestMatch::KEY)
      state
    end

    def apply_deathmatch_test_profile(table, options, session_id, profile)
      current = deathmatch_editable_test_state(table)
      unless current && current.session_id(@games) == session_id &&
          current.room.table['game_options'].to_s == options
        alert(_('The table changed while you were editing. Open its settings again.'))
        return false
      end
      updated = current.game.options_from_json(options).merge(GameRoomDeathmatch::TestMatch::KEY => profile)
      result = run_network_task(_('Saving table settings')) do
        @transport.change_game_options(table: current.room.table, options: JSON.generate(updated),
          expected_options: options, expected_session_id: current.session_id(@games))
      end
      alert(_('The table changed while you were editing. Open its settings again.')) if result == false
      result == true
    end

    def deathmatch_test_profile
      GameRoomDeveloper.table_profile(self.class.normalized_settings)
    end
  end
end

EltenGameRoom.prepend(GameRoomDeveloper::ProgramSettings)
