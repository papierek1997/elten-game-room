require_relative 'service'
require_relative '../../game_room_analytics_storage'
require_relative '../../game_room_server_tables'

module GameRoomDartsRankings
  module Runtime
    include GameRoomServerTables::Runtime

    def darts_rankings_enabled?
      server_tables_available?
    end

    def darts_rankings_service
      return unless darts_rankings_enabled?
      return unless respond_to?(:app_runtime) && (runtime = app_runtime) && !Session.name.to_s.empty?
      @darts_rankings_lock ||= Mutex.new
      @darts_rankings_lock.synchronize do
        if @darts_rankings_context && !@darts_rankings_context.current?(runtime)
          close_darts_rankings_context
        end
        unless @darts_rankings_service
          @darts_rankings_context = GameRoomLogin.new(runtime)
          context = @darts_rankings_context
          enabled = -> { @darts_rankings_context.equal?(context) && darts_rankings_enabled? && context.current?(app_runtime) }
          job = nil
          service = Service.new(program: self, user: context.user, login: context, storage: GameRoomAnalyticsStorage.new(self), enabled: enabled,
            trigger: -> { job&.request })
          next nil if service.last_error
          job = GameRoomAnalyticsJob.new(trigger: -> { @statistics_extension ? @statistics_extension.trigger('darts_rankings_upload') : false },
            enabled: enabled, persist_during_retry: true, last_error: -> { service.last_error }) do |token, upload|
            service.flush(token, upload: upload)
            service.work_status
          end
          @darts_rankings_service, @darts_rankings_job = service, job
          job.request
        end
        @darts_rankings_service
      end
    rescue StandardError
      nil
    end

    def darts_rankings_tick
      return unless darts_rankings_enabled?
      darts_rankings_service
      @darts_rankings_job&.tick
    end

    def run_darts_rankings_job(token)
      @darts_rankings_job&.run(token)
    end

    def stop_darts_rankings
      @darts_rankings_lock ||= Mutex.new
      @darts_rankings_lock.synchronize do
        close_darts_rankings_context
      end
    end

    private

    def close_darts_rankings_context
      @darts_rankings_job&.close
      @darts_rankings_service&.close
      @darts_rankings_context = @darts_rankings_service = @darts_rankings_job = nil
    end
  end
end
