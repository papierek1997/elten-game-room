require_relative 'progression_service'

module GameRoomDeathmatch
  # The unreleased branch has no production progression deployment. Live tests
  # explicitly select the separate diagnostic application's UUID in memory.
  module ProgressionRuntime
    attr_reader :deathmatch_progression_app

    def deathmatch_progression_app=(uuid)
      raise ArgumentError, 'Invalid Deathmatch progression application' unless uuid.nil? ||
        uuid.is_a?(String) && uuid.match?(/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/) && uuid != server_app_uuid
      stop_deathmatch_progression
      @deathmatch_progression_app = uuid&.dup&.freeze
    end

    def deathmatch_progression
      return unless @deathmatch_progression_app && (runtime = app_runtime)
      account = Session.name.to_s.downcase
      return if account.empty?
      (@deathmatch_progression_lock ||= Mutex.new).synchronize do
        context = [runtime, account, @deathmatch_progression_app]
        if @deathmatch_progression_context != context || !@deathmatch_progression
          close_deathmatch_progression
          service = ProgressionService.new(new, account: account, app_uuid: context[2],
            valid: -> { @deathmatch_progression_context.equal?(context) && app_runtime.equal?(runtime) && Session.name.to_s.downcase == account })
          @deathmatch_progression_context = context.freeze
          @deathmatch_progression = service
        end
        @deathmatch_progression
      end
    end

    def deathmatch_progression_tick
      # Do not create a real store/outbox merely because a test table is open.
      @deathmatch_progression&.tick
    end

    def stop_deathmatch_progression
      (@deathmatch_progression_lock ||= Mutex.new).synchronize { close_deathmatch_progression }
    end

    private

    def close_deathmatch_progression
      @deathmatch_progression&.close
      @deathmatch_progression = @deathmatch_progression_context = nil
    end
  end
end
