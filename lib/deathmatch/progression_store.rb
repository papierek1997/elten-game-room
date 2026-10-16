require 'json'
require_relative 'progression'
require_relative 'progression_schema'

module GameRoomDeathmatch
  class ProgressionStore
    FIELDS = %w[event_key account day season kind payload].freeze
    def initialize(program, app_uuid:, table: nil)
      raise ArgumentError, 'Missing isolated Deathmatch application' if app_uuid.to_s.empty?
      @table = table || program.server_table('deathmatch_xp', app_uuid)
    end

    def profile(account, day: Progression.day(GameRoomClock.now))
      ProgressionLedger.new(read(account)).profile(day)
    end

    def read(account, after: 0)
      rows = []
      cursor = after
      loop do
        page = @table.select(where: {'account' => account.downcase, '__id' => {'gt' => cursor}},
          order: [['__id', 'asc']], limit: 1000)
        raise IOError, 'Invalid Deathmatch reward page' unless page.is_a?(Array)
        break if page.empty?
        page.each do |row|
          raise IOError, 'Invalid Deathmatch reward row' unless ProgressionLedger.valid?(row) && row['account'].casecmp?(account)
          raise IOError, 'Unordered Deathmatch reward page' unless row['__id'] > cursor
          cursor = row['__id']
          rows << row
        end
      end
      rows
    end

    def publish(values)
      row = values.slice(*FIELDS)
      raise ArgumentError, 'Invalid Deathmatch reward' unless ProgressionLedger.valid?(row.merge('__id' => 1))
      existing = @table.select(where: {'event_key' => row.fetch('event_key')}, order: [['__id', 'asc']], limit: 1).first
      if existing
        raise IOError, 'Conflicting Deathmatch reward' unless ProgressionLedger.valid?(existing) && existing.slice(*FIELDS) == row
        return existing
      end
      result = @table.insert(row)
      raise IOError, 'Reward acknowledgement missing' unless ProgressionLedger.valid?(result) && result.slice(*FIELDS) == row
      result
    end
  end
end
