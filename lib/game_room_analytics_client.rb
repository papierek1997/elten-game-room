require "uri"
require_relative "game_room_login"

class GameRoomAnalyticsClient
  REQUEST_TIMEOUT = 5

  # Reports and uploads share a store and a client. Never make the host's
  # extension worker wait for a multi-page interactive read. The durable
  # queue retries on its next tick without acknowledging any entries.
  def self.try_upload(lock)
    return :busy unless lock.try_lock
    begin
      yield
    ensure
      lock.unlock
    end
  end

  # A filtered or grouped request can be capped independently of the scan
  # that found its keys. Each page must account for new identities. Only a
  # pre-insert lookup allows absent keys; reports must account for every one.
  def self.lookup_pages(keys, column, error:, optional: false)
    pending = keys.to_h { |key| [key, true] }
    raise error, "Duplicate analytics lookup key" unless pending.size == keys.size
    result = []
    until pending.empty?
      rows = yield pending.keys
      unless rows.is_a?(Array) && rows.size <= pending.size &&
          rows.all? { |row| row.is_a?(Hash) && pending.delete(row[column]) }
        raise error, "Invalid analytics lookup page"
      end
      break if rows.empty? && optional
      raise error, "Incomplete analytics lookup" if rows.empty?
      result.concat(rows)
    end
    result
  end

  def initialize(client, app_uuid:, tables:, error:, cancellation_token: nil, headers: nil, login: nil)
    @client, @error = client, error
    headers = login.headers if login
    parameters = client.respond_to?(:api_data) ? client.method(:api_data).parameters : []
    options = {timeout: REQUEST_TIMEOUT, cancellation_token: cancellation_token}
    options[:headers] = headers if headers
    @options = options.select do |key, _|
      parameters.any? { |kind, name| kind == :keyrest || ([:key, :keyreq].include?(kind) && name == key) }
    end.freeze
    root = "/api/v1/apps/#{URI.encode_www_form_component(app_uuid).gsub('*', '%2A')}/tables"
    @rows_paths = tables.map { |table| "#{root}/#{table}/rows" }.freeze
  end

  def api_data(method, path, params = nil)
    data = @client.api_data(method, path, params, **@options)
    rows_query = (method == "GET" && @rows_paths.include?(path)) ||
      (method == "POST" && @rows_paths.any? { |rows| path == "#{rows}/query" ||
        (path == "#{rows}/bulk" && params.is_a?(Hash) && params["operation"] == "insert") })
    if rows_query && !(data.is_a?(Hash) && data["rows"].is_a?(Array))
      raise @error, "Invalid analytics rows response"
    end
    data
  end
end
