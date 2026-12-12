require "date"
require "digest"
require "thread"
require_relative "game_room_analytics_client"

module GameRoomStatistics
  class Unavailable < StandardError; end
  class UnsafeReport < Unavailable; end

  module Schema
    ACCOUNTS = "statistics_accounts".freeze
    EVENTS = "statistics_events".freeze
    HIDDEN = %w[__insertion_user __last_update_user __insertion_time __last_update_time].freeze
    FIELDS = %w[event_key kind game day_key mode person].freeze
    TABLES = {
      ACCOUNTS => {
        "visibility" => "shared", "unique_per_user" => true,
        "columns" => {"marker" => "integer"},
        "permissions" => ["select", "insert", "update"],
        "limits" => {"max_select_limit" => 1}
      },
      EVENTS => {
        "visibility" => "public", "filtered_columns" => HIDDEN, "filter_for" => "everyone",
        "columns" => {"event_key" => "string:64", "kind" => "string:16", "game" => "string:32",
          "day_key" => "integer", "mode" => "string:8", "person" => "integer"},
        "permissions" => ["select", "insert"],
        "indexes" => [["event_key"], ["day_key", "kind"], ["game", "day_key"]],
        "limits" => {"max_select_limit" => 2000}
      }
    }.freeze
  end

  class Store
    KINDS = %w[visit player started completed].freeze
    MATCH_KINDS = %w[started completed].freeze
    READ_FIELDS = (Schema::FIELDS + ["__id"]).freeze
    MODES = %w[humans bots solo].freeze
    PAYLOAD_FIELDS = %w[kind game day_key mode match].freeze
    UPLOAD_CHUNK = 25
    UPLOAD_SECONDS = 1.0
    READ_SNAPSHOT_SECONDS = 15.0
    CANONICAL_CACHE_LIMIT = 4096

    def initialize(app_uuid:, user:, login: nil, client: nil, api: nil, current_user: nil,
      monotonic: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @login = login
      @app_uuid, @user = app_uuid.to_s, user.to_s
      @client = client || EltenLink::Client.new
      @api = api || EltenLink::Apps
      @current_user = current_user || -> { Session.name }
      @monotonic = monotonic
      @mutex = Mutex.new
    end

    def write_batch(payloads, cancellation_token: nil)
      GameRoomAnalyticsClient.try_upload(@mutex) do
        # Even an uncertain write invalidates the dialog's short read snapshot.
        @read_snapshot = nil
        check_context!(cancellation_token)
        raise ArgumentError, "Statistics batch must be an array" unless payloads.is_a?(Array)
        return 0 if payloads.empty?
        deadline = @monotonic.call + UPLOAD_SECONDS
        client = operation_client(cancellation_token)
        verify_schema_with_client!(client)
        table = @api.table(client, @app_uuid, Schema::EVENTS)
        confirmed = 0
        payloads.each_slice([UPLOAD_CHUNK, @page_limit].min) do |payload_chunk|
          check_context!(cancellation_token)
          values = payload_chunk.map { |payload| write_values(payload, cancellation_token, client) }
          unique = {}
          values.each do |value|
            assert_equivalent!(unique[value["event_key"]], value) if unique.key?(value["event_key"])
            unique[value["event_key"]] ||= value
          end
          existing = existing_records(table, unique.keys, cancellation_token)
          check_context!(cancellation_token)
          missing = unique.values.reject do |value|
            row = existing[value["event_key"]]
            assert_equivalent!(row, value) if row
            row != nil
          end
          unless missing.empty?
            rows = table.insert_many(missing)
            check_context!(cancellation_token)
            expected = missing.to_h { |value| [value["event_key"], value] }
            unless rows.is_a?(Array) && rows.length == missing.length && rows.all? { |row|
                row.is_a?(Hash) && row["__id"].is_a?(Integer) && row["__id"] > 0 &&
                  expected.key?(row["event_key"]) && expected[row["event_key"]].all? { |key, value| row[key] == value }
              } && rows.map { |row| row["event_key"] }.uniq.length == rows.length &&
                rows.map { |row| row["__id"] }.uniq.length == rows.length
              raise Unavailable, "Statistics bulk write was not confirmed"
            end
          end
          confirmed += payload_chunk.length
          # Yield between confirmed chunks, never half-acknowledge an HTTP
          # operation. A single slow chunk still makes progress on the retry.
          break if @monotonic.call >= deadline
        end
        check_context!(cancellation_token)
        confirmed
      end
    end

    private def assert_equivalent!(row, values)
      fields = %w[started completed].include?(values["kind"]) ? Schema::FIELDS - ["day_key"] : Schema::FIELDS
      unless valid_record?(row) && fields.all? { |key| row[key] == values[key] }
        raise UnsafeReport, "A statistics record conflicts with its original report"
      end
    end

    private def existing_records(table, keys, token)
      if keys.length == 1
        rows = table.select(where: {"event_key" => keys.first}, columns: Schema::FIELDS,
          order: [["__id", "asc"]], limit: 1)
        check_context!(token)
        raise Unavailable, "Invalid statistics lookup" unless rows.is_a?(Array) && rows.length <= 1 &&
          rows.all? { |row| valid_record?(row) && row["event_key"] == keys.first }
        return rows.empty? ? {} : {keys.first => rows.first}
      end
      first_records(table, keys, token: token, require_all: false)
    end

    def verify_schema!
      verify_schema_with_client!(operation_client(nil))
    end

    private def verify_schema_with_client!(client)
      tables = @api.schema(client, @app_uuid).dig("data", "server", "tables").to_h
      accounts, events = tables[Schema::ACCOUNTS].to_h, tables[Schema::EVENTS].to_h
      account_permissions = accounts["permissions"].to_h
      event_permissions = events["permissions"].to_h
      safe = accounts["visibility"] == "shared" && accounts["unique_per_user"] == true &&
        accounts["columns"].to_h.keys.sort == ["marker"] &&
        %w[select insert update].all? { |key| account_permissions[key] == true } &&
        %w[delete creator_share guest_share].none? { |key| account_permissions[key] == true } &&
        events["visibility"] == "public" && events["filter_for"] == "everyone" &&
        events["filtered_columns"].to_a.sort == Schema::HIDDEN.sort &&
        events["columns"].to_h.keys.sort == Schema::FIELDS.sort &&
        %w[select insert].all? { |key| event_permissions[key] == true } &&
        %w[update delete].none? { |key| event_permissions[key] == true }
      raise UnsafeReport, "Statistics have not been configured with the required privacy protections" unless safe
      @page_limit = [[events.dig("limits", "max_select_limit").to_i, 1].max, 1000].min
      true
    end

    def report(period, cancellation_token: nil, reuse_snapshot: false)
      @mutex.synchronize do
        check_context!(cancellation_token)
        client = operation_client(cancellation_token)
        verify_schema_with_client!(client)
        table = @api.table(client, @app_uuid, Schema::EVENTS)
        check_context!(cancellation_token)
        metadata = read_metadata(table, cancellation_token, reuse: reuse_snapshot)
        first_day = metadata[:first_day]
        people, visitors, game_people, games, seen = {}, {}, {}, {}, {}
        totals = {"started" => 0, "completed" => 0}
        each_record(table, period, metadata, cancellation_token) do |row|
          next if seen[row["event_key"]]
          seen[row["event_key"]] = true
          kind = row["kind"]
          if kind == "visit"
            visitors[row["person"]] = true
            next
          end
          game = games[row["game"]] ||= {"id" => row["game"].dup, "players" => 0, "started" => 0, "completed" => 0,
            "modes" => MODES.to_h { |mode| [mode, {"started" => 0, "completed" => 0}] }}
          if kind == "player"
            people[row["person"]] = true
            (game_people[row["game"]] ||= {})[row["person"]] = true
          else
            totals[kind] += 1
            game[kind] += 1
            game["modes"][row["mode"]][kind] += 1
          end
        end
        games.each { |id, row| row["players"] = game_people.fetch(id, {}).length }
        check_context!(cancellation_token)
        {"visitors" => visitors.length, "players" => people.length, "started" => totals["started"],
          "completed" => totals["completed"], "games" => games.values,
          "first_day" => first_day, "partial" => !!(first_day && period.from_day && period.from_day < first_day)}
      end
    end

    def years(today:, cancellation_token: nil)
      @mutex.synchronize do
        check_context!(cancellation_token)
        # Refresh can still load the selected period if reading the list of
        # years fails. Discard its old boundary even if schema lookup fails.
        @read_snapshot = nil
        client = operation_client(cancellation_token)
        verify_schema_with_client!(client)
        table = @api.table(client, @app_uuid, Schema::EVENTS)
        check_context!(cancellation_token)
        first_day = read_metadata(table, cancellation_token, reuse: false)[:first_day]
        first_year = first_day ? first_day / 10000 : today.year
        check_context!(cancellation_token)
        first_year <= today.year ? (first_year..today.year).to_a.reverse : [today.year]
      end
    end

    private

    def check_context!(token)
      token.raise_if_cancelled! if token
      ensure_user!
    end

    def read_metadata(table, token, reuse:)
      if reuse && @read_snapshot && @monotonic.call < @read_snapshot[:at] + READ_SNAPSHOT_SECONDS
        return @read_snapshot
      end
      @read_snapshot = nil
      id = snapshot_id(table)
      check_context!(token)
      first_day, last_day = collection_bounds(table, id)
      check_context!(token)
      @read_snapshot = {id: id, first_day: first_day, last_day: last_day, at: @monotonic.call, canonical: {}}
    end

    def snapshot_id(table)
      rows = table.select(columns: ["__id"], order: [["__id", "desc"]], limit: 1)
      raise Unavailable, "Invalid statistics snapshot" unless rows.is_a?(Array) && rows.size <= 1
      return 0 if rows.empty?
      row = rows.first
      unless row.is_a?(Hash) && row["__id"].is_a?(Integer) && row["__id"] > 0
        raise Unavailable, "Invalid statistics snapshot"
      end
      row["__id"]
    end

    def collection_bounds(table, snapshot)
      return if snapshot <= 0
      rows = table.select(where: {"__id" => {"lte" => snapshot}},
        aggregates: {"first_day" => {"function" => "min", "column" => "day_key"},
          "last_day" => {"function" => "max", "column" => "day_key"}}, limit: 1)
      first, last = rows.first.values_at("first_day", "last_day") if rows.is_a?(Array) && rows.length == 1 && rows.first.is_a?(Hash)
      unless valid_day?(first) && valid_day?(last) && first <= last
        raise Unavailable, "Invalid statistics collection date"
      end
      [first, last]
    end

    def each_record(table, period, metadata, token)
      from, to = period.from_day, period.to_day
      dates = period_dates(from, to)
      upper, first, last = metadata.values_at(:id, :first_day, :last_day)
      return if upper.zero? || to < first || (from && from > last)

      whole_snapshot = (!from || from <= first) && to >= last
      scope = whole_snapshot ? {} : period_scope(dates, first, last)
      cursor = 0
      seen_matches, cache = {}, metadata.fetch(:canonical)
      loop do
        check_context!(token)
        first_page = cursor.zero?
        # ELTEN accepts only one comparison per column. Read forward and
        # discard the suffix beyond the confirmed append-only boundary.
        rows = table.select(where: scope.merge("__id" => {"gte" => cursor + 1}),
          columns: READ_FIELDS, order: [["__id", "asc"]], limit: @page_limit)
        check_context!(token)
        raise Unavailable, "Invalid statistics page" unless rows.is_a?(Array) && rows.length <= @page_limit
        break if rows.empty?
        candidates, selected = {}, []
        rows.each do |row|
          unless row.is_a?(Hash) && row["__id"].is_a?(Integer) && row["__id"] > cursor
            raise Unavailable, "Invalid or out-of-order statistics record"
          end
          cursor = row["__id"]
          next if cursor > upper
          unless valid_record?(row) && row["day_key"].between?(first, last) && matches_scope?(row, scope)
            raise Unavailable, "Invalid statistics record"
          end
          # A broad request may scan beyond its date boundaries. A first
          # occurrence outside the interval must still suppress later retries.
          next unless whole_snapshot || in_period?(row, from, to)

          selected << row
          key = row["event_key"]
          if MATCH_KINDS.include?(row["kind"]) && !seen_matches.key?(key)
            candidates[key] = row
            seen_matches[key] = true
          end
        end
        # On the first page of a long period, switch only if an entire ID
        # scan costs fewer pages than just checking that page's missing keys.
        # Restart before emitting any totals, with the same upper boundary.
        if !whole_snapshot && first_page && dates.first && dates.last - dates.first >= 29 &&
            upper < rows.length * (candidates.count { |key, _| !cache.key?(key) } / 100)
          whole_snapshot, scope, cursor = true, {}, 0
          seen_matches.clear
          next
        end
        # If every date is included, the first row in this ID scan is already
        # the canonical row. A bounded period copies only older missing rows.
        canonical = whole_snapshot ? candidates : canonical_records(table, candidates, upper, token, cache)
        selected.each do |row|
          if MATCH_KINDS.include?(row["kind"])
            key = row["event_key"]
            next unless candidates[key].equal?(row)
            row = canonical.fetch(key)
          end
          yield row if in_period?(row, from, to)
        end
        break if cursor >= upper
      end
    end

    def in_period?(row, from, to)
      row["day_key"] <= to && (!from || row["day_key"] >= from)
    end

    def matches_scope?(row, scope)
      filter = scope["day_key"]
      case filter
      when Integer then row["day_key"] == filter
      when Hash then filter["gte"] ? row["day_key"] >= filter["gte"] : row["day_key"] <= filter.fetch("lte")
      else true
      end
    end

    def canonical_records(table, candidates, snapshot, token, cache)
      records = candidates.keys.to_h { |key| [key, cache[key]] }.compact
      (candidates.keys - records.keys).each_slice([@page_limit, 100].min) do |chunk|
        first = first_record_ids(table, chunk, token, snapshot: snapshot)
        older = {}
        first.each do |key, id|
          row = candidates.fetch(key)
          raise Unavailable, "Invalid canonical statistics identity" if id > row["__id"]
          id == row["__id"] ? records[key] = row : older[key] = id
        end
        records.merge!(records_by_id(table, older, token))
        raise Unavailable, "Invalid canonical match kind" unless chunk.all? { |key| MATCH_KINDS.include?(records.fetch(key)["kind"]) }
        chunk.each { |key| cache[key] = records.fetch(key).freeze }
        cache.shift while cache.length > CANONICAL_CACHE_LIMIT
      end
      records
    end

    def first_records(table, keys, token:, require_all:, snapshot: nil)
      expected = first_record_ids(table, keys, token, snapshot: snapshot, optional: !require_all)
      records_by_id(table, expected, token)
    end

    def first_record_ids(table, keys, token, snapshot: nil, optional: false)
      first = lookup_pages(keys, "event_key", token, optional: optional) do |pending|
        scope = {"event_key" => {"in" => pending}}
        scope["__id"] = {"lte" => snapshot} if snapshot
        table.select(where: scope, columns: ["event_key"], group_by: ["event_key"],
          aggregates: {"first_id" => {"function" => "min", "column" => "__id"}}, limit: pending.length)
      end
      raise Unavailable, "Invalid canonical statistics identities" unless first.all? { |row|
        row["first_id"].is_a?(Integer) && row["first_id"] > 0 && (!snapshot || row["first_id"] <= snapshot)
      }
      first.to_h { |row| [row["event_key"], row["first_id"]] }
    end

    def records_by_id(table, expected, token)
      rows = lookup_pages(expected.values, "__id", token) do |pending|
        table.select(where: {"__id" => {"in" => pending}}, columns: READ_FIELDS, limit: pending.length)
      end
      unless rows.length == expected.size && rows.all? { |row| valid_record?(row) && expected[row["event_key"]] == row["__id"] }
        raise Unavailable, "Invalid canonical statistics records"
      end
      rows.to_h { |row| [row["event_key"], row] }
    end

    def lookup_pages(keys, column, token, optional: false)
      GameRoomAnalyticsClient.lookup_pages(keys, column, error: Unavailable, optional: optional) do |pending|
        check_context!(token)
        rows = yield pending
        check_context!(token)
        rows
      end
    end

    def period_dates(from, to)
      raise ArgumentError, "Invalid statistics period" unless valid_day?(to)
      last = Date.strptime(to.to_s, "%Y%m%d")
      return [nil, last] unless from
      raise ArgumentError, "Invalid statistics period" unless valid_day?(from)
      first = Date.strptime(from.to_s, "%Y%m%d")
      raise ArgumentError, "Invalid statistics period length" unless (last - first).between?(0, 365)
      [first, last]
    end

    def period_scope(dates, first_day, last_day)
      first, last = dates
      return {"day_key" => last.strftime("%Y%m%d").to_i} if first == last
      before = first ? first - Date.strptime(first_day.to_s, "%Y%m%d") : 0
      after = Date.strptime(last_day.to_s, "%Y%m%d") - last
      # Use the more selective date bound on the server without an IN list
      # for every day. Recheck both requested bounds before counting locally.
      filter = before > after ? {"gte" => first.strftime("%Y%m%d").to_i} : {"lte" => last.strftime("%Y%m%d").to_i}
      {"day_key" => filter}
    end

    def valid_record?(row)
      return false unless row.is_a?(Hash) && row["event_key"].is_a?(String) && /\A[0-9a-f]{64}\z/.match?(row["event_key"]) &&
        KINDS.include?(row["kind"]) && valid_day?(row["day_key"]) && row["person"].is_a?(Integer)
      if row["kind"] == "visit"
        row["game"] == "" && row["mode"] == "" && row["person"] > 0
      else
        /\A[a-z][a-z0-9_]{0,31}\z/.match?(row["game"].to_s) && MODES.include?(row["mode"]) &&
          (row["kind"] == "player" ? row["person"] > 0 : row["person"] == 0)
      end
    end

    def ensure_user!
      raise Unavailable, "The account changed while statistics were being processed" if @user.empty? || !@current_user.call.to_s.casecmp?(@user)
    end

    def operation_client(token)
      GameRoomAnalyticsClient.new(@client, login: @login, app_uuid: @app_uuid,
        tables: [Schema::ACCOUNTS, Schema::EVENTS], error: Unavailable, cancellation_token: token)
    end

    def person_id(token, client)
      check_context!(token)
      return @person_id if @person_id
      table = @api.table(client, @app_uuid, Schema::ACCOUNTS)
      row = table.upsert("marker" => 1)
      check_context!(token)
      unless row.is_a?(Hash) && row["__id"].is_a?(Integer) && row["__id"] > 0
        raise Unavailable, "The private statistics identity could not be verified"
      end
      id = row["__id"]
      verified = table.select(where: {"__id" => id}, include_access: true, limit: 1).first
      check_context!(token)
      unless verified.is_a?(Hash) && verified["__id"] == id && verified["marker"] == 1 &&
          verified["__access"].is_a?(Hash) && verified["__access"]["owner"] == true
        raise Unavailable, "The private statistics identity could not be verified"
      end
      @person_id = id
    end

    def write_values(payload, token, client)
      unless payload.is_a?(Hash) && (payload.keys - PAYLOAD_FIELDS).empty?
        raise ArgumentError, "Invalid statistics payload"
      end
      kind, game, mode = payload["kind"].to_s, payload["game"].to_s, payload["mode"].to_s
      day = payload["day_key"]
      raise ArgumentError, "Invalid statistics day" unless valid_day?(day)
      raise ArgumentError, "Invalid statistics kind" unless KINDS.include?(kind)
      if kind == "visit"
        raise ArgumentError, "A visit must not contain a game" unless game.empty? && mode.empty? && payload["match"].to_s.empty?
      else
        raise ArgumentError, "Invalid statistics game or mode" unless /\A[a-z][a-z0-9_]{0,31}\z/.match?(game) && MODES.include?(mode)
      end
      person = %w[visit player].include?(kind) ? person_id(token, client) : 0
      identity = if person > 0
        raise ArgumentError, "A personal activity must not identify a match" unless payload["match"].to_s.empty?
        [kind, person, day, game, mode]
      else
        match = payload["match"].to_s
        raise ArgumentError, "Invalid statistics match identity" unless /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/.match?(match)
        [kind, match]
      end
      {"event_key" => Digest::SHA256.hexdigest(identity.join("\0")), "kind" => kind, "game" => game,
        "day_key" => day, "mode" => mode, "person" => person}
    end

    def valid_day?(day)
      day.is_a?(Integer) && day.between?(19700101, 99991231) && Date.strptime(day.to_s, "%Y%m%d").strftime("%Y%m%d").to_i == day
    rescue Date::Error
      false
    end
  end
end
