require_relative 'progression'

module GameRoomDeathmatch
  # Configuration only: no built-in public badges, XP weekends or deadlines.
  # The first published definition of a season/challenge is immutable here.
  # Historical badges are derived from that season's retained XP, not today's.
  class Campaign
    MODES = %w[deathmatch team lms hill].freeze
    MAX_DEFINITIONS = 512
    attr_reader :seasons, :challenges

    def initialize(season_rows = [], challenge_rows = [])
      @seasons = definitions(season_rows, 'season') { |row, data| valid_season?(row, data) }
      @challenges = definitions(challenge_rows, 'challenge') { |row, data| valid_challenge?(row, data) }
      freeze
    end

    def modes(day)
      @seasons[Progression.season(day)]&.fetch('modes') || MODES
    end

    def badges(profile, language: 'en')
      profile.fetch(:season_totals, {}).flat_map do |season, total|
        config = @seasons[season.to_s]
        next [] unless config
        level = Progression.level(total, seasonal: true)[:level]
        config['badges'].filter_map do |badge|
          next if level < badge['level']
          {season: season.to_s, level: badge['level'], title: title(badge['title'], language)}
        end
      end.sort_by { |badge| [badge[:season], badge[:level]] }
    end

    # Supply complete immutable account ledgers for accurate daily farming/caps.
    # A partial date-only excerpt cannot reconstruct those limits.
    def progress(id, rows, account: nil)
      definition = @challenges.fetch(id)
      kind = definition['kind']
      raise ArgumentError, 'Personal challenge needs an account' if kind == 'rounds' && account.to_s.empty?
      ledgers = {}
      units = 0
      rows.sort_by { |row| row.fetch('__id') }.each do |row|
        ledger = ledgers[row.fetch('account').downcase] ||= ProgressionLedger.new
        duplicate = ledger.events.key?(row.fetch('event_key'))
        credit = ledger.add(row)
        next if duplicate || row['day'] < definition['from'] || row['day'] >= definition['until']
        if kind == 'community_xp'
          units += credit
        elsif row['account'].casecmp?(account) && row['kind'] == 'round'
          payload = JSON.parse(row['payload'])
          units += 1 if !payload['bots'] && payload['humans'] >= 2 && payload['mode'] == definition['mode']
        end
      end
      target = definition['target'] * (kind == 'community_xp' ? Progression::SCALE : 1)
      {value: units, target: target, complete: units >= target}
    end

    # An explicit configuration may advertise a scheduled bonus. No schedule is
    # activated by shipping this module; reward integration remains opt-in.
    def bonus_percent(epoch, completed: [])
      @challenges.filter_map do |id, definition|
        bonus = definition['bonus']
        bonus['percent'] if completed.include?(id) && bonus && epoch >= bonus['from'] && epoch < bonus['until']
      end.max || 100
    end

    private

    def definitions(rows, key)
      raise ArgumentError, 'Too many campaign definitions' unless rows.is_a?(Array) && rows.length <= MAX_DEFINITIONS
      result = {}
      rows.sort_by { |row| row.fetch('__id') }.each do |row|
        raise ArgumentError, 'Invalid campaign record' unless row['__id'].is_a?(Integer) && row['__id'] > 0 &&
          row['payload'].is_a?(String) && row['payload'].bytesize <= 2048
        data = JSON.parse(row['payload'])
        raise ArgumentError, 'Invalid campaign definition' unless data.is_a?(Hash) && data['version'] == 1 && yield(row, data)
        result[row.fetch(key)] ||= JSON.parse(JSON.generate(data), freeze: true)
      end
      result.freeze
    end

    def valid_season?(row, data)
      row['season'].is_a?(String) && row['season'].match?(/\A[0-9]{4}-(?:winter|spring|summer|autumn)\z/) &&
        data['modes'].is_a?(Array) && !data['modes'].empty? && data['modes'].uniq == data['modes'] &&
        (data['modes'] - MODES).empty? && data['badges'].is_a?(Array) && data['badges'].length <= 8 &&
        data['badges'].all? { |badge| badge.is_a?(Hash) && badge['level'].is_a?(Integer) &&
          badge['level'].between?(2, 65_535) && valid_title?(badge['title']) } &&
        data['badges'].map { |badge| badge['level'] }.uniq.length == data['badges'].length
    end

    def valid_challenge?(row, data)
      return false unless row['challenge'].is_a?(String) && row['challenge'].match?(/\A[a-z0-9_-]{1,64}\z/) &&
        row['season'].is_a?(String) && valid_title?(data['title']) && %w[community_xp rounds].include?(data['kind']) &&
        data['target'].is_a?(Integer) && data['target'].between?(1, 100_000_000) &&
        valid_day?(data['from']) && valid_day?(data['until']) && data['from'] < data['until'] &&
        Progression.season(data['from']) == row['season'] &&
        Progression.season((Date.iso8601(data['until']) - 1).iso8601) == row['season']
      return false if data['kind'] == 'rounds' && !MODES.include?(data['mode'])
      bonus = data['bonus']
      !bonus || bonus.is_a?(Hash) && %w[from until percent].all? { |key| bonus[key].is_a?(Integer) } &&
        bonus['from'] >= 1_577_836_800 && bonus['until'] > bonus['from'] && bonus['until'] - bonus['from'] <= 604_800 &&
        bonus['percent'].between?(100, 400)
    end

    def valid_day?(value)
      value.is_a?(String) && value.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/) && Date.iso8601(value).year >= 2020
    rescue ArgumentError
      false
    end

    def valid_title?(value)
      value.is_a?(Hash) && value.key?('en') && value.size.between?(1, 16) &&
        value.all? { |key, title| key.is_a?(String) && key.match?(/\A[a-z]{2,3}\z/) &&
          title.is_a?(String) && title.length.between?(1, 80) && !title.match?(/[[:cntrl:]]/) }
    end

    def title(titles, language)
      titles[language.to_s.downcase.split(/[-_]/).first] || titles.fetch('en')
    end
  end

  class CampaignStore
    def initialize(program, app_uuid:)
      @program, @app_uuid = program, app_uuid
    end

    def read
      tables = %w[deathmatch_seasons deathmatch_challenges].map do |name|
        table = @program.server_table(name, @app_uuid)
        rows, cursor = [], 0
        loop do
          page = table.select(where: {'__id' => {'gt' => cursor}}, order: [['__id', 'asc']], limit: 100)
          raise IOError, 'Invalid campaign page' unless page.is_a?(Array)
          break if page.empty?
          page.each do |row|
            raise IOError, 'Unordered campaign records' unless row.is_a?(Hash) && row['__id'].is_a?(Integer) && row['__id'] > cursor
            cursor = row['__id']
            rows << row
            raise IOError, 'Campaign definition limit exceeded' if rows.length > Campaign::MAX_DEFINITIONS
          end
        end
        rows
      end
      Campaign.new(*tables)
    end
  end
end
