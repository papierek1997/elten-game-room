# AppTable#select and #query turn missing rows into [] before returning.
# Reject that at the SDK boundary, where an empty result is still distinct
# from a malformed reply. Other operations have their own response shapes.
class GameRoomTableClient
  def initialize(client)
    @client = client
  end

  def api_data(method, path, params = nil, **options)
    value = @client.api_data(method, path, params, **options)
    if (method == "GET" && path.end_with?("/rows")) ||
        (method == "POST" && path.end_with?("/rows/query"))
      unless value.is_a?(Hash) && value["rows"].is_a?(Array)
        raise EltenLink::Error.new("Missing table rows", code: "api_error")
      end
    end
    value
  end
end
