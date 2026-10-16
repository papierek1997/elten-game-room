require_relative 'progression_outbox'
require_relative 'campaign'
require_relative '../game_room_background'
require_relative '../network_errors'

module GameRoomDeathmatch
  class ProgressionService
    MEMORY_LIMIT = 512
    BATCH_SIZE = 25
    RETRIES = [30, 60, 120, 300].freeze
    attr_reader :last_error, :campaign, :campaign_error

    def initialize(program, account:, app_uuid:, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
      server_clock: -> { GameRoomClock.now }, valid: -> { true }, work: nil, store: nil, outbox: nil, campaign_store: nil)
      @account, @clock, @server_clock, @valid = account.downcase, clock, server_clock, valid
      @work = work || GameRoomBackground::Work.new(runtime: program.class.app_runtime)
      @store = store
      @store_factory = -> { ProgressionStore.new(program, app_uuid: app_uuid) }
      @campaign_store = campaign_store || CampaignStore.new(program, app_uuid: app_uuid)
      @campaign_requested = true
      @outbox = outbox || ProgressionOutbox.new(program, account: @account, app_uuid: app_uuid)
      @pending, @requested, @profiles, @ledgers, @cursors = {}, {}, {}, {}, {}
      @closed, @blocked, @backlog = false, false, true
      @failures, @retry_at = 0, 0.0
      @lock = Mutex.new
      request_profiles([@account])
    end

    def request_profiles(accounts, refresh: false)
      @lock.synchronize do
        accounts.each { |account| @requested[account.downcase] = true if refresh || !@profiles.key?(account.downcase) }
      end
    end

    def profile(account)
      value = @lock.synchronize { @profiles[account.to_s.downcase] }
      return unless value
      day = Progression.day(@server_clock.call)
      return value if value[:day] == day
      season = Progression.season(day)
      totals = value.fetch(:season_totals)
      value.merge(day: day, season: season, daily_active: 0,
        seasonal: Progression.level(totals[season] || totals[season.to_sym] || 0, seasonal: true)).freeze
    rescue GameRoomNetworkErrors::ClockUnavailable
      value
    end

    def request_campaign
      @lock.synchronize { @campaign_requested = true }
    end

    def record(rows)
      copies = rows.map do |row|
        raise ArgumentError, 'Developer rewards cannot enter the real XP service' if row.is_a?(Hash) && row.key?('developer_test')
        raise ArgumentError, 'Invalid Deathmatch reward proposal' unless ProgressionLedger.valid?(row.merge('__id' => 1))
        JSON.parse(JSON.generate(row), freeze: true)
      end
      @lock.synchronize do
        return false if @closed || @blocked || @pending.length + copies.length > MEMORY_LIMIT
        copies.each do |row|
          old = @pending[row['event_key']]
          raise ArgumentError, 'Conflicting Deathmatch reward proposal' if old && old != row
          @pending[row['event_key']] = row
        end
      end
      true
    end

    def tick
      return close unless @valid.call
      return if @closed
      if (outcome = @work.take)
        result, error = outcome
        complete(result, error)
      end
      return if @blocked || @work.busy?
      @lock.synchronize do
        upload = @clock.call >= @retry_at
        return if @pending.empty? && (!upload || @requested.empty? && !@backlog && !@campaign_requested)
        rows = @pending.values.first(BATCH_SIZE)
        accounts = upload ? @requested.keys : []
        campaign = upload && @campaign_requested
        if @work.start { flush(rows, accounts, upload, campaign) }
          @inflight_rows, @inflight_accounts = rows, accounts
          rows.each { |row| @pending.delete(row['event_key']) }
          accounts.each { |account| @requested.delete(account) }
          @campaign_requested = false if campaign
        end
      end
    end

    def close
      return if @closed
      @closed = true
      @work.close
    end

    private

    def flush(rows, accounts, upload, campaign)
      raise GameRoomNetworkErrors::ClockUnavailable, 'Deathmatch account changed' unless @valid.call
      pending = @outbox.merge(rows)
      return {profiles: {}, backlog: !pending.empty?, persisted: true} unless upload
      @store ||= @store_factory.call
      completed = []
      begin
        pending.first(BATCH_SIZE).each do |row|
          raise GameRoomNetworkErrors::ClockUnavailable, 'Deathmatch account changed' unless @valid.call
          @store.publish(row)
          completed << row['event_key']
          accounts |= [row['account']]
        end
      ensure
        @outbox.acknowledge(completed) unless completed.empty?
      end
      day = Progression.day(@server_clock.call)
      profiles = accounts.to_h do |account|
        raise GameRoomNetworkErrors::ClockUnavailable, 'Deathmatch account changed' unless @valid.call
        fresh = @store.read(account, after: @cursors.fetch(account, 0))
        ledger = @ledgers[account] ||= ProgressionLedger.new
        fresh.each { |row| ledger.add(row) }
        @cursors[account] = fresh.last['__id'] unless fresh.empty?
        [account, JSON.parse(JSON.generate(ledger.profile(day)), symbolize_names: true, freeze: true)]
      end
      result = {profiles: profiles, backlog: pending.length > completed.length, persisted: true, uploaded: true}
      if campaign
        begin
          result[:campaign] = @campaign_store.read
          result[:campaign_error] = nil
        rescue StandardError => error
          # A broken optional calendar must not discard earned XP or block play.
          # Expose the error; retry only on an explicit refresh/new table.
          result[:campaign_error] = error
        end
      end
      result
    end

    def complete(result, error)
      @lock.synchronize do
        if error
          @inflight_rows.each { |row| @pending[row['event_key']] ||= row }
          @inflight_accounts.each { |account| @requested[account] = true }
          @last_error = error
          if GameRoomNetworkErrors.transient?(error)
            delay = RETRIES[[@failures, RETRIES.length - 1].min]
            @retry_at = @clock.call + GameRoomNetworkErrors.retry_delay(error, normal: delay, rate_limit: delay)
            @failures += 1
          else
            @blocked = true
          end
          Log.warning("Deathmatch progression unavailable: #{error.class}: #{error.message}") if defined?(Log)
        else
          @profiles.merge!(result.fetch(:profiles))
          @campaign = result[:campaign] if result.key?(:campaign)
          @campaign_error = result[:campaign_error] if result.key?(:campaign_error)
          if result[:campaign_error] && defined?(Log)
            error = result[:campaign_error]
            Log.warning("Deathmatch campaign unavailable: #{error.class}: #{error.message}")
          end
          @backlog = result.fetch(:backlog)
          if result[:uploaded]
            @last_error, @failures, @retry_at = nil, 0, 0.0
          end
        end
        @inflight_rows = @inflight_accounts = nil
      end
    end
  end
end
