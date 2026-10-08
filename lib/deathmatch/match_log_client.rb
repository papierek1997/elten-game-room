require_relative 'match_log'

module GameRoomDeathmatch
  module MatchLogClient
    def update_table_control(session)
      @match_log_server_start = session['__server_started_at']
      super
    end

    private

    def synchronize_match_log(replay)
      unless defined?(@match_log_enabled)
        @match_log_enabled = @program.respond_to?(:deathmatch_preferences, true) &&
          @program.send(:deathmatch_preferences)['match_log'] == true
      end
      return unless @match_log_enabled
      @match_log ||= MatchLog.new(program: @program, match_id: @base_match, viewer: @viewer,
        initial_players: @initial_players || replay.players, clock: @clock, server_started_at: @match_log_server_start)
      unless @logged_replay.equal?(replay) && @logged_owner == @owner
        @match_log.observe(replay, owner: @owner, host: host?)
        @logged_replay, @logged_owner = replay, @owner
      end
      @match_log.attach_engine(host? ? @engine : nil)
    rescue StandardError => error
      @match_log_enabled = false
      Log.warning("Deathmatch match log unavailable: #{error.class}") if defined?(Log)
    end

    def refresh_match_log_setting
      enabled = @program.respond_to?(:deathmatch_preferences, true) &&
        @program.send(:deathmatch_preferences)['match_log'] == true
      @match_log&.close('disabled') if !enabled && @match_log_enabled
      @match_log = nil unless enabled
      @logged_replay = nil unless enabled
      @match_log_enabled = enabled
      synchronize_match_log(@replay) if @replay
    end
  end
end
