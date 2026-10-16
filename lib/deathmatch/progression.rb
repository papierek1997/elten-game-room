require 'date'
require 'digest'
require 'json'
require_relative '../../games/krowa_support/warsaw_date'

module GameRoomDeathmatch
  # Integer ten-thousandths preserve the 25% assist and private-room fractions.
  # This is a client-side reward policy, not a server anti-cheat boundary.
  module Progression
    SCALE = 10_000
    ACTIVE_DAILY_CAP = 100 * SCALE
    PROFESSION_LEVELS = {'soldier' => 1, 'berserker' => 25, 'partisan' => 50, 'mercenary' => 75}.freeze
    SEASONS = %w[winter spring summer autumn].freeze
    module_function

    def day(epoch)
      GameRoomKrowa::WarsawDate.today_id(clock: -> { Time.at(epoch) })
    end

    def season(day)
      date = Date.iso8601(day)
      if date.month == 12
        "#{date.year}-winter"
      elsif date.month <= 2
        "#{date.year - 1}-winter"
      else
        "#{date.year}-#{SEASONS[(date.month - 3) / 3 + 1]}"
      end
    end

    def kill_xp(killer_level, victim_level)
      difference = victim_level - killer_level
      return 10 if difference >= 10
      return 9 if difference >= 1
      return 8 if difference >= -19
      return 6 if difference >= -40
      3
    end

    def farm_percent(ordinal)
      return 100 if ordinal <= 75
      return 90 if ordinal <= 100
      return 70 if ordinal <= 150
      50
    end

    # Tunable launch curve: costs are 200, 250, 350, 450, ... XP.
    # Timing targets depend on measured play; this formula does not promise them.
    def level_cost(level, seasonal: false)
      cost = (level == 1 ? 200 : 100 * level + 50) * SCALE
      seasonal ? cost / 4 : cost
    end

    def level(units, seasonal: false)
      remaining = [units, 0].max
      # From level 2 onward, cumulative cost is exactly 50 * level**2 XP.
      # Integer square root avoids a loop proportional to an imported total.
      step = 50 * SCALE / (seasonal ? 4 : 1)
      current = [Integer.sqrt(remaining / step), 1].max
      remaining -= step * current**2 if current > 1
      {level: current, progress: remaining, required: level_cost(current, seasonal: seasonal)}
    end

    def professions(level)
      PROFESSION_LEVELS.select { |_, required| level >= required }.keys
    end

    def event_key(match, event, account, kind)
      Digest::SHA256.hexdigest([match, event, account.downcase, kind].join("\0"))
    end

    def display(units)
      whole, fraction = units.divmod(SCALE)
      fraction.zero? ? whole.to_s : "#{whole}.#{fraction.to_s.rjust(4, '0').sub(/0+\z/, '')}"
    end
  end

  # Reducing immutable rows (first server ID wins) avoids read-modify-write
  # totals. Concurrent clients or an uncertain insert may duplicate a row,
  # but cannot duplicate the resulting XP. Never trust a later duplicate.
  class ProgressionLedger
    KINDS = %w[kill assist active objective round].freeze
    attr_reader :total, :seasons, :daily_active, :pairs, :events, :conflicts

    def initialize(rows = [])
      @total, @seasons, @daily_active = 0, Hash.new(0), Hash.new(0)
      @pairs, @events, @conflicts = Hash.new(0), {}, []
      raise ArgumentError, 'Malformed Deathmatch rewards' unless rows.is_a?(Array) && rows.all? { |row| self.class.valid?(row) }
      rows.sort_by { |row| row.fetch('__id') }.each { |row| add(row) }
    end

    def add(row)
      raise ArgumentError, 'Malformed Deathmatch reward' unless self.class.valid?(row)
      @account ||= row.fetch('account').downcase
      raise ArgumentError, 'Mixed Deathmatch accounts' unless row.fetch('account').casecmp?(@account)
      key = row.fetch('event_key')
      if (previous = @events[key])
        @conflicts << key if comparable(previous) != comparable(row) && @conflicts.length < 32
        return 0
      end
      raise ArgumentError, 'Out-of-order Deathmatch rewards' if @last_id && row['__id'] <= @last_id
      @last_id = row['__id']
      @events[key] = JSON.parse(JSON.generate(row), freeze: true)
      payload = JSON.parse(row.fetch('payload'))
      kind, day = row.values_at('kind', 'day')
      units = 0
      unless payload['bots'] || payload['humans'] < 2
        units = payload.fetch('base')
        if kind == 'kill'
          pair = [day, payload.fetch('victim').downcase]
          @pairs[pair] += 1
          units = units * Progression.farm_percent(@pairs[pair]) / 100
        end
        units /= 2 if payload['private']
        if kind == 'active'
          units = [units, [Progression::ACTIVE_DAILY_CAP - @daily_active[day], 0].max].min
          @daily_active[day] += units
        end
      end
      @total += units
      @seasons[row['season']] += units
      units
    end

    def profile(day)
      season = Progression.season(day)
      {day: day, total: @total, main: Progression.level(@total), season: season,
        seasonal: Progression.level(@seasons[season], seasonal: true),
        season_totals: @seasons.dup, daily_active: @daily_active[day]}
    end

    def self.valid?(row)
      return false unless row.is_a?(Hash) && row['__id'].is_a?(Integer) && row['__id'] > 0 &&
        row['event_key'].is_a?(String) && row['event_key'].match?(/\A[0-9a-f]{64}\z/) &&
        row['account'].is_a?(String) && row['account'].length.between?(1, 64) && KINDS.include?(row['kind']) &&
        row['day'].is_a?(String) && row['day'].match?(/\A\d{4}-\d{2}-\d{2}\z/) && row['season'] == Progression.season(row['day']) &&
        row['payload'].is_a?(String) && row['payload'].bytesize <= 2048
      p = JSON.parse(row['payload'])
      return false unless p.is_a?(Hash) && p['base'].is_a?(Integer) && p['base'].between?(0, 10 * Progression::SCALE) &&
        [true, false].include?(p['private']) && [true, false].include?(p['bots']) &&
        p['humans'].is_a?(Integer) && p['humans'].between?(0, 8)
      return false if %w[kill assist].include?(row['kind']) && (!p['victim'].is_a?(String) || !p['victim'].length.between?(1, 64))
      return false if %w[kill assist].include?(row['kind']) && p['victim'].casecmp?(row['account'])
      return false if row['kind'] == 'kill' && ![3, 6, 8, 9, 10].map { |xp| xp * Progression::SCALE }.include?(p['base'])
      return false if row['kind'] == 'assist' && ![3, 6, 8, 9, 10].map { |xp| xp * Progression::SCALE / 4 }.include?(p['base'])
      return false if %w[active objective].include?(row['kind']) && p['base'] != Progression::SCALE
      row['kind'] != 'round' || p['base'].zero? && %w[deathmatch team lms hill].include?(p['mode'])
    rescue ArgumentError, TypeError, JSON::ParserError
      false
    end

    private

    def comparable(row)
      row.values_at('account', 'day', 'season', 'kind', 'payload')
    end
  end
end
