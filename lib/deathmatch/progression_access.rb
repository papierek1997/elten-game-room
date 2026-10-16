require_relative '../network_errors'

module GameRoomDeathmatch
  # Explicit, read-only admission probe. Call from a managed network task, not
  # a frame. A broken connection is not permission to create an unranked table.
  module ProgressionAccess
    module_function

    def check(program, account:)
      uuid = program.class.deathmatch_progression_app
      return :not_configured if uuid.nil?
      return :unavailable if account.to_s.empty?
      rows = program.server_table('deathmatch_xp', uuid).select(where: {'account' => account.downcase}, limit: 1)
      raise IOError, 'Invalid Deathmatch access response' unless rows.is_a?(Array)
      :available
    rescue StandardError => error
      raise if GameRoomNetworkErrors.cancelled?(error)
      raise unless GameRoomNetworkErrors.expected?(error) || error.is_a?(IOError)
      code = error.respond_to?(:code) ? error.code.to_s : ''
      status = error.respond_to?(:status) ? error.status.to_i : 0
      if code == 'apps.tables.stamp_required' || (status == 403 && code.start_with?('apps.tables.'))
        :denied
      else
        Log.warning("Deathmatch access check failed: #{error.class}: #{error.message}") if defined?(Log)
        :unavailable
      end
    end
  end
end
