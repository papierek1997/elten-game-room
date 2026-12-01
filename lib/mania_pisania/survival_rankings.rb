require_relative 'scoring'
require_relative 'survival_stream'
require_relative '../game_participants'
require_relative '../game_room_analytics_client'

module GameRoomTyping
  module SurvivalRankings
    PERSONAL = 'typing_survival_records'.freeze
    PUBLIC = 'typing_survival_scores'.freeze
    DIFFICULTIES = SurvivalRules::DURATIONS.keys.freeze
    DISPLAY_LIMIT = 100
    MAX_SCORE = 100_000_000_000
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

    def score_text(score)
      format('%.2f', score.fdiv(100))
    end

    class Store
      def initialize(program, server_tables:, account: -> { [Session.name, Session.token] }, client: nil)
        @app_uuid = program.server_app_uuid
        @server_tables, @account = server_tables, account
        @user, @session_token = account.call.map { |value| value.to_s.dup.freeze }
        @receipt_scope = [@app_uuid, @user.downcase].freeze
        @client = client || EltenLink::Client.new
      end

      def available_to?(viewer = @user)
        user, token = @account.call
        @server_tables&.available? && !@user.empty? && !@session_token.empty? &&
          GameRoomParticipants.same?(@user, user) && @session_token == token &&
          GameRoomParticipants.same?(@user, viewer)
      end

      def record(difficulty, score, token: nil)
        validate_candidate!(difficulty, score)
        table, = tables(PERSONAL, PUBLIC, token: token)
        previous = best(table, difficulty, token)
        return claim_record(previous, difficulty, score) if previous && previous.fetch('score') >= score

        written = insert(table, difficulty, score, token)
        SurvivalRankings.update_receipt(@receipt_scope, difficulty) do |receipts, key|
          prior = receipts[key]
          id = written.fetch('__id')
          receipts[key] = [score, id] if !prior || score > prior.first || (score == prior.first && id < prior.last)
        end
        # With simultaneous finishes, only the earliest confirmed row at the
        # current maximum can offer publication.
        claim_record(best(table, difficulty, token), difficulty, score)
      end

      def publish(difficulty, score, token: nil)
        validate_candidate!(difficulty, score)
        personal, public_table = tables(PERSONAL, PUBLIC, token: token)
        return :unchanged unless best(personal, difficulty, token)&.fetch('score') == score
        previous = best(public_table, difficulty, token)
        return :unchanged if previous && previous.fetch('score') >= score

        insert(public_table, difficulty, score, token)
        :published
      end

      def ranking(difficulty, token: nil)
        raise ArgumentError, 'Invalid Survival difficulty' unless DIFFICULTIES.include?(difficulty)
        table, = tables(PUBLIC, token: token)
        rows = checked(token) do
          table.select(where: {'difficulty'=>difficulty}, columns: ['__insertion_user'],
            group_by: ['__insertion_user'], aggregates: {'score'=>{'function'=>'max', 'column'=>'score'}},
            order: [['score', 'desc'], ['__insertion_user', 'asc']], limit: DISPLAY_LIMIT)
        end
        raise Unavailable, 'Invalid Survival ranking response' unless rows.is_a?(Array) && rows.length <= DISPLAY_LIMIT
        previous, place = nil, 0
        rows.each_with_index.map do |row, index|
          raise Unavailable, 'Invalid Survival ranking row' unless row.is_a?(Hash)
          score, user = row.values_at('score', '__insertion_user')
          raise Unavailable, 'Invalid Survival ranking row' unless valid_score?(score) &&
            user.is_a?(String) && !user.empty? && user.valid_encoding?
          place = index + 1 if score != previous
          previous = score
          [place.to_s, user, SurvivalRankings.score_text(score)]
        end
      end

      private

      def claim_record(best_row, difficulty, score)
        return false unless best_row
        SurvivalRankings.update_receipt(@receipt_scope, difficulty) do |receipts, key|
          receipt = receipts[key]
          next false unless receipt
          best_score, best_id = best_row.values_at('score', '__id')
          matches = score == best_score && receipt == [best_score, best_id]
          superseded = best_score > receipt.first || (best_score == receipt.first && best_id < receipt.last)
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

      def best(table, difficulty, token)
        rows = checked(token) do
          table.select(where: {'__insertion_user'=>@user, 'difficulty'=>difficulty},
            order: [['score', 'desc'], ['__id', 'asc']], limit: 1)
        end
        raise Unavailable, 'Invalid Survival record response' unless rows.is_a?(Array) && rows.length <= 1
        row = rows.first
        validate_row!(row, difficulty) if row
        row
      end

      def insert(table, difficulty, score, token)
        row = checked(token) { table.insert('difficulty'=>difficulty, 'score'=>score) }
        validate_row!(row, difficulty, author: false)
        raise Unavailable, 'Survival record write was not confirmed' unless row['score'] == score
        row
      end

      def validate_row!(row, difficulty, author: true)
        unless row.is_a?(Hash) && row['__id'].is_a?(Integer) && row['__id'].positive? &&
            row['difficulty'] == difficulty && valid_score?(row['score']) &&
            (!(author || row.key?('__insertion_user')) || GameRoomParticipants.same?(row['__insertion_user'], @user))
          raise Unavailable, 'Invalid Survival record'
        end
      end

      def validate_candidate!(difficulty, score)
        raise ArgumentError, 'Invalid Survival score' unless DIFFICULTIES.include?(difficulty) && valid_score?(score)
      end

      def valid_score?(score)
        score.is_a?(Integer) && score.between?(1, MAX_SCORE)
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
