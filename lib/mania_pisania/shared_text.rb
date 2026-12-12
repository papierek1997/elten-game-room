# encoding: UTF-8
require 'digest'
require_relative '../game_action_payload'
require_relative 'text'
require_relative 'text_library'
require_relative 'text_selection'

module GameRoomTyping
  using GameRoomLocalization::Translations
  # Bounded fragments use the existing atomic LiveSessions action writer.
  # Only a host-confirmed selection is supplied here, never the local library.
  module SharedText
    MAX_BYTES = TextLibrary::MAX_BYTES
    CHUNK_BYTES = 1000
    MAX_PARTS = 4096
    UUID_PLACEHOLDER = '00000000-0000-0000-0000-000000000000'.freeze
    # A handover can replace the initial epoch with a SHA-256 hex digest.
    EPOCH_PLACEHOLDER = ('0' * 64).freeze
    # The action sequence can grow between preparation and writing.
    MAX_SEQUENCE = (1 << 63) - 1
    module_function

    def required?(options, players, owner: nil, transfer: nil)
      # After a handoff, the only player can also become the host. A
      # partially transmitted source must still be finished before start.
      return true if transfer && shareable?(options)
      others = owner && players.to_a.any? { |player| !player.to_s.casecmp?(owner.to_s) }
      (players.to_a.length > 1 || others) && shareable?(options)
    end

    def shareable?(options)
      options && options['variant'] == 'free' && %w[local pasted].include?(options['text'])
    end

    def parts(item, game_id:, round:, packet:, limits:, normalized: false)
      packet_limit, stack_entries = limits.values_at('max_stack_entry_bytes', 'max_stack_entries')
      too_large = _('This action contains too much data and was not sent.')
      raise ArgumentError, too_large unless packet_limit.to_i.positive? && stack_entries.to_i > 1

      text = item.fetch('text')
      text = Document.checked_text(text) unless normalized
      raise ArgumentError, _('A shared text may contain at most 1000000 UTF-8 bytes.') if text.bytesize > MAX_BYTES
      title = GameRoomContent.utf8(item.fetch('title')).each_char.take(150).join.freeze
      max_parts = [MAX_PARTS, stack_entries - 1].min # The round starts with a separate write.
      fitted_parts(text, max_parts: max_parts, title: title) do |part|
        packet_fits?(game_id, action_data(round, part), packet, packet_limit)
      end
    end

    # Measure the complete native write, not just its JSON fragment.
    def fitted_parts(text, max_parts:, title: nil)
      chunks = split_text(text)
      digest = Digest::SHA256.hexdigest(text).freeze
      too_large = _('This action contains too much data and was not sent.')
      loop do
        raise ArgumentError, too_large if chunks.length > max_parts
        parts = chunks.each_with_index.map do |chunk, index|
          part = {'digest' => digest, 'index' => index, 'total' => chunks.length, 'text' => chunk}
          part['title'] = title if title && index == 0
          part.freeze
        end
        resized = parts.flat_map do |part|
          chunk = part.fetch('text')
          next [chunk] if yield(part)

          midpoint = chunk.length / 2
          raise ArgumentError, too_large if midpoint.zero?
          [chunk[0...midpoint].freeze, chunk[midpoint..].freeze]
        end
        return parts.freeze if resized.length == chunks.length
        chunks = resized
      end
    end

    def action_data(round, part)
      {'action' => 'text_part', 'round' => round, 'part' => part}
    end

    def packet_bytes(game_id, data, metadata)
      events = GameRoomActionPayload.commands(game_id, data).map do |event|
        GameRoomEventProtocol.normalized(event).merge('move_id' => UUID_PLACEHOLDER)
      end
      packet = GameRoomEventProtocol.game_action_packet(**metadata, sequence: MAX_SEQUENCE,
        control_epoch: EPOCH_PLACEHOLDER, controller: false, events: events)
      JSON.generate(packet).bytesize
    end

    def packet_fits?(game_id, data, metadata, limit)
      packet_bytes(game_id, data, metadata) <= limit
    rescue ArgumentError
      false # Even before native framing a single action can exceed MAX_EVENTS.
    end

    def split_text(text)
      chunks, offset = [], 0
      while offset < text.bytesize
        edge = [offset + CHUNK_BYTES, text.bytesize].min
        # Both the verified source and checkpoint JSON are UTF-8. Move
        # back over at most three continuation bytes at a chunk boundary.
        edge -= 1 while edge > offset && edge < text.bytesize && (text.getbyte(edge) & 0xc0) == 0x80
        raise ArgumentError, 'Invalid text encoding' if edge == offset
        chunks << text.byteslice(offset, edge - offset).freeze
        offset = edge
      end
      chunks
    end

    def next_index(transfer, part)
      return 0 unless transfer && transfer.values_at(:digest, :total) == part.values_at('digest', 'total')
      return 0 if part.key?('title') && transfer[:title] != part['title']

      transfer[:chunks].length
    end

    def accumulate(transfer, part, max_parts:, max_bytes:)
      return false unless part.is_a?(Hash)
      digest, title, index, total, text = part.values_at('digest', 'title', 'index', 'total', 'text')
      title = transfer[:title] if index.is_a?(Integer) && index > 0 && transfer
      return false unless digest.is_a?(String) && digest.match?(/\A[0-9a-f]{64}\z/)
      return false unless !title || (title.is_a?(String) && title.valid_encoding? && title.length <= 150)
      return false unless index.is_a?(Integer) && total.is_a?(Integer) && total.between?(1, max_parts) && index.between?(0, total - 1)
      return false unless text.is_a?(String) && text.valid_encoding? && !text.empty? && text.bytesize <= CHUNK_BYTES
      return false if index == 0 && transfer && transfer.values_at(:digest, :title, :total) == [digest, title, total]
      transfer = {digest: digest, title: title, total: total, chunks: []} if index == 0
      return false unless transfer && transfer.values_at(:digest, :title, :total) == [digest, title, total] && transfer[:chunks].length == index
      bytes = transfer.fetch(:bytes, 0) + text.bytesize
      return false if bytes > max_bytes
      chunks = transfer[:chunks] + [text.dup.freeze]
      return false if chunks.length == total && Digest::SHA256.hexdigest(chunks.join) != digest
      transfer.merge(chunks: chunks.freeze, bytes: bytes).freeze
    end

    def apply(state, part)
      transfer = accumulate(state[:text_transfer], part, max_bytes: MAX_BYTES, max_parts: MAX_PARTS)
      return false unless transfer && transfer[:title].is_a?(String)
      digest, title, total, chunks = transfer.values_at(:digest, :title, :total, :chunks)
      selection = TextSelection.descriptor(state[:options])
      return false if selection && (digest != selection['text_sha256'] || title != selection['text_title'])
      if chunks.length == total
        joined = chunks.join
        return false unless Document.checked_text(joined) == joined
        return false if selection && joined.length != selection['text_characters']
        state[:shared_text] = {'title' => title, 'text' => joined, 'id' => "shared:#{digest}"}.freeze
      end
      state[:text_transfer] = transfer
      true
    rescue UnsupportedCharacters, ArgumentError
      false
    end
  end
end
