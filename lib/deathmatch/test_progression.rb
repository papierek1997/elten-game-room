require_relative 'test_match'
require_relative 'progression'
require_relative '../game_room_clock'

module GameRoomDeathmatch
  # Only a single test match's ledger, entirely in memory. It has no store,
  # worker or outbox and cannot publish to either production or test tables.
  class TestProgression
    LIMIT = 4096
    attr_reader :last_error

    def initialize(config, clock: -> { GameRoomClock.now })
      raise ArgumentError, 'Invalid developer profile' unless GameRoomDeathmatch::TestMatch.valid?(config)
      @config, @clock = config.dup.freeze, clock
      @ledgers, @events, @sequence = {}, {}, 0
    end

    def developer_test?; true; end
    def campaign; nil; end
    def request_campaign; end
    def request_profiles(*, **); end
    def unlock_professions?; @config['unlock_professions']; end

    def profile(account)
      day = GameRoomDeathmatch::Progression.day(@clock.call)
      ledger = @ledgers[account.to_s.downcase]
      result = (ledger || GameRoomDeathmatch::ProgressionLedger.new).profile(day)
      result[:total] += starting_xp(@config['main_level'])
      result[:main] = GameRoomDeathmatch::Progression.level(result[:total])
      seasonal = starting_xp(@config['seasonal_level']) / 4
      result[:season_totals][result[:season]] = result[:season_totals].fetch(result[:season], 0) + seasonal
      result[:seasonal] = GameRoomDeathmatch::Progression.level(result[:season_totals][result[:season]], seasonal: true)
      result[:profession_level] = unlock_professions? ? 1000 : result[:main][:level]
      result
    rescue GameRoomNetworkErrors::ClockUnavailable
      nil
    end

    def record(rows)
      rows.each do |row|
        raise ArgumentError, 'Only marked test rewards are accepted' unless row['developer_test'] == true &&
          GameRoomDeathmatch::ProgressionLedger.valid?(row.merge('__id' => 1))
        key = row.fetch('event_key')
        if (previous = @events[key])
          raise ArgumentError, 'Conflicting test reward' unless previous == row
          next
        end
        if @events.length >= LIMIT
          @last_error = :test_limit
          return false
        end
        account = row.fetch('account').downcase
        raise ArgumentError, 'Too many test profiles' if !@ledgers.key?(account) && @ledgers.length >= 8
        @sequence += 1
        (@ledgers[account] ||= GameRoomDeathmatch::ProgressionLedger.new).add(row.merge('__id' => @sequence))
        @events[key] = JSON.parse(JSON.generate(row), freeze: true)
      end
      true
    end

    private

    def starting_xp(level)
      level == 1 ? 0 : 50 * level**2 * GameRoomDeathmatch::Progression::SCALE
    end
  end
end
