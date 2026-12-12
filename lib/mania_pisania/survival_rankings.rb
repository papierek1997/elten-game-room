require_relative 'survival_stream'
require_relative '../game_participants'
require_relative '../game_room_analytics_client'

module GameRoomTyping
  module SurvivalRankings
    PERSONAL = 'typing_survival_records'.freeze
    PUBLIC = 'typing_survival_scores'.freeze
    DIFFICULTIES = SurvivalRules::DURATIONS.keys.freeze
    DISPLAY_LIMIT = 100
    MAX_WORDS = 1_000_000_000
    COLUMNS = {'difficulty'=>'string:8', 'score'=>'integer'}.freeze
    TABLES = {PERSONAL=>'shared', PUBLIC=>'public'}.transform_values do |visibility|
      {'visibility'=>visibility, 'unique_per_user'=>false, 'columns'=>COLUMNS,
        'permissions'=>%w[select insert], 'indexes'=>[%w[difficulty score]],
        'limits'=>{'max_select_limit'=>DISPLAY_LIMIT}}
    end.freeze
    Unavailable = Class.new(StandardError)
    RECEIPT_LOCK = Mutex.new
    module_function

    # A focus change is not a decision. Keep at most one undisplayed offer
    # per difficulty for the current account, even if the table UI reopens.
    # Only the client which actually earned a new private record queues it.
    def pending_offers(user)
      owner = user.to_s.downcase
      if @offer_owner != owner
        @offer_owner = owner
        @pending_offers = {}
      end
      @pending_offers
    end

    # A confirmed private write is not consent. If its follow-up read fails,
    # another screen for this account can verify that exact row before asking.
    # Never infer ownership of a tie from the score alone.
    def update_receipt(scope, difficulty)
      RECEIPT_LOCK.synchronize do
        if @receipt_scope != scope
          @receipt_scope = scope
          @receipts = {}
        end
        yield @receipts, difficulty
      end
    end

    def candidate(replay, viewer)
      options = replay.state[:options].to_h
      return unless replay.finished? && options['variant'] == 'survival'
      difficulty = options['difficulty']
      return unless DIFFICULTIES.include?(difficulty)
      player = replay.players.find { |name| GameRoomParticipants.same?(name, viewer) && GameRoomParticipants.human?(name) }
      return unless player

      best = replay.state[:survival_bests]&.[](player.downcase)
      [difficulty, best] if best&.positive?
    end

    class Store
      def initialize(program, server_tables:, account: -> { [Session.name, Session.token] }, client: nil)
        @app_uuid = program.server_app_uuid
        @host, @server_tables, @account = program.class, server_tables, account
        @runtime = @host.app_runtime if @host.respond_to?(:app_runtime)
        @user, @session_token = account.call.map { |value| value.to_s.dup.freeze }
        @receipt_scope = [@app_uuid, @user.downcase].freeze
        @client = client || EltenLink::Client.new
      end

      def available_to?(viewer = @user)
        return false if @runtime && !@runtime.equal?(@host.app_runtime)
        user, token = @account.call
        provider = @host.server_table_access if @host.respond_to?(:server_table_access)
        (provider || @server_tables)&.available? && !@user.empty? && !@session_token.empty? &&
          GameRoomParticipants.same?(@user, user) && @session_token == token &&
          GameRoomParticipants.same?(@user, viewer)
      end

      def record(difficulty, words, token: nil)
        validate_word_count!(words)
        category = word_count_category(difficulty)
        table, = tables(PERSONAL, PUBLIC, token: token)
        previous = best(table, category, token)
        return claim_record(previous, category, words) if previous && previous.fetch('score') >= words

        written = insert(table, category, words, token)
        SurvivalRankings.update_receipt(@receipt_scope, category) do |receipts, key|
          prior = receipts[key]
          id = written.fetch('__id')
          receipts[key] = [words, id] if !prior || words > prior.first || (words == prior.first && id < prior.last)
        end
        # With simultaneous finishes, only the earliest confirmed row at the
        # current maximum can offer publication.
        claim_record(best(table, category, token), category, words)
      end

      def publish(difficulty, words, token: nil)
        validate_word_count!(words)
        category = word_count_category(difficulty)
        personal, public_table = tables(PERSONAL, PUBLIC, token: token)
        return :unchanged unless best(personal, category, token)&.fetch('score') == words
        previous = best(public_table, category, token)
        return :unchanged if previous && previous.fetch('score') >= words

        insert(public_table, category, words, token)
        :published
      end

      def ranking(difficulty, token: nil)
        category = word_count_category(difficulty)
        table, = tables(PUBLIC, token: token)
        rows = checked(token) do
          table.select(where: {'difficulty'=>category}, columns: ['__insertion_user'],
            group_by: ['__insertion_user'], aggregates: {'score'=>{'function'=>'max', 'column'=>'score'}},
            order: [['score', 'desc'], ['__insertion_user', 'asc']], limit: DISPLAY_LIMIT)
        end
        raise Unavailable, 'Invalid Survival ranking response' unless rows.is_a?(Array) && rows.length <= DISPLAY_LIMIT
        previous, place = nil, 0
        rows.each_with_index.map do |row, index|
          raise Unavailable, 'Invalid Survival ranking row' unless row.is_a?(Hash)
          words, user = row.values_at('score', '__insertion_user')
          raise Unavailable, 'Invalid Survival ranking row' unless valid_word_count?(words) &&
            user.is_a?(String) && !user.empty? && user.valid_encoding?
          place = index + 1 if words != previous
          previous = words
          [place.to_s, user, words.to_s]
        end
      end

      private

      def claim_record(best_row, category, words)
        return false unless best_row
        SurvivalRankings.update_receipt(@receipt_scope, category) do |receipts, key|
          receipt = receipts[key]
          next false unless receipt
          best_words, best_id = best_row.values_at('score', '__id')
          matches = words == best_words && receipt == [best_words, best_id]
          superseded = best_words > receipt.first || (best_words == receipt.first && best_id < receipt.last)
          receipts.delete(key) if matches || superseded
          matches
        end
      end

      def tables(*names, token:)
        headers = {'X-Elten-Name'=>@user, 'X-Elten-Token'=>@session_token}
        client = GameRoomAnalyticsClient.new(@client, app_uuid: @app_uuid, tables: names,
          error: Unavailable, cancellation_token: token, headers: headers)
        schema = checked(token) { EltenLink::Apps.schema(client, @app_uuid) }
        definitions = schema&.dig('data', 'server', 'tables')
        names.map do |name|
          definition = definitions&.[](name)
          permissions = definition['permissions'] if definition.is_a?(Hash)
          unless definition.is_a?(Hash) && definition['columns'] == COLUMNS && definition['visibility'] == TABLES[name]['visibility'] &&
              definition['unique_per_user'] == false && permissions.is_a?(Hash) &&
              %w[select insert].all? { |action| permissions[action] == true } &&
              %w[update delete creator_share guest_share].none? { |action| permissions[action] == true }
            raise Unavailable, 'Survival ranking tables are unavailable'
          end
          EltenLink::Apps.table(client, @app_uuid, name)
        end
      end

      def best(table, category, token)
        rows = checked(token) do
          table.select(where: {'__insertion_user'=>@user, 'difficulty'=>category},
            order: [['score', 'desc'], ['__id', 'asc']], limit: 1)
        end
        raise Unavailable, 'Invalid Survival record response' unless rows.is_a?(Array) && rows.length <= 1
        row = rows.first
        validate_row!(row, category) if row
        row
      end

      def insert(table, category, words, token)
        row = checked(token) { table.insert('difficulty'=>category, 'score'=>words) }
        validate_row!(row, category, author: false)
        raise Unavailable, 'Survival record write was not confirmed' unless row['score'] == words
        row
      end

      def validate_row!(row, category, author: true)
        unless row.is_a?(Hash) && row['__id'].is_a?(Integer) && row['__id'].positive? &&
            row['difficulty'] == category && valid_word_count?(row['score']) &&
            (!(author || row.key?('__insertion_user')) || GameRoomParticipants.same?(row['__insertion_user'], @user))
          raise Unavailable, 'Invalid Survival record'
        end
      end

      def word_count_category(difficulty)
        raise ArgumentError, 'Invalid Survival difficulty' unless DIFFICULTIES.include?(difficulty)
        # The existing table also holds weighted scores under plain difficulty keys.
        "w:#{difficulty}"
      end

      def validate_word_count!(words)
        raise ArgumentError, 'Invalid Survival word count' unless valid_word_count?(words)
      end

      def valid_word_count?(words)
        words.is_a?(Integer) && words.between?(1, MAX_WORDS)
      end

      def checked(token)
        token&.raise_if_cancelled!
        raise Unavailable, 'Survival ranking account or access changed' unless available_to?
        value = yield
        token&.raise_if_cancelled!
        raise Unavailable, 'Survival ranking account or access changed' unless available_to?
        value
      end
    end
  end
end
