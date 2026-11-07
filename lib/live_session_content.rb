require_relative 'game_session_content'

class GameRoomLiveSessionStore
  module Content
    private

    def content_metadata(metadata)
      options, content = GameRoomSessionContent.extract(metadata['game_options'])
      if content
        unless metadata['protocol'] == CURRENT_DISCOVERY_PROTOCOL
          raise GameRoomSessionContent::Error, 'Table content cannot replace a required game protocol'
        end
        metadata = metadata.merge('game_options' => options, 'protocol' => CONTENT_DISCOVERY_PROTOCOL,
          GameRoomSessionContent::METADATA_KEY => content)
        maximum = endpoint.limits.to_h.fetch('max_metadata_bytes', 8192) if endpoint.respond_to?(:limits)
        raise GameRoomSessionContent::Error, 'Table content is too large' if JSON.generate(metadata).bytesize > (maximum || 8192)
      elsif (parsed = JSON.parse(options)).is_a?(Hash) && parsed.key?(GameRoomSessionContent::REFERENCE_KEY)
        raise GameRoomSessionContent::Error, 'Table content is missing'
      end
      metadata
    rescue JSON::ParserError
      metadata
    end

    def content_discovery(metadata)
      result = metadata.reject { |key, _| key == GameRoomSessionContent::METADATA_KEY }
      if result.key?('game_options')
        result['game_options'] = GameRoomSessionContent.extract(result['game_options']).first
      end
      result
    end

    def room_content(table_id)
      @mutex.synchronize { @rooms[table_id]&.content }
    end

    def hydrate_options(table_id, options)
      GameRoomSessionContent.hydrate(options, room_content(table_id))
    end

    def content_record(table_id, kind, data)
      return data unless %w[room_created room_state game_started].include?(kind)
      manifest = room_content(table_id)
      result = data.dup
      %w[options game_options expected_options].each do |key|
        result[key] = GameRoomSessionContent.wire(result[key], manifest) if result.key?(key)
      end
      result
    end

    def session_content(session)
      value = session.metadata.to_h[GameRoomSessionContent::METADATA_KEY]
      return nil unless GameRoomSessionContent.valid?(value)
      value.to_h { |key, item| [key, item.dup.freeze] }.freeze
    end
  end

  include Content
end
