require 'json'
require 'zlib'
require 'base64'
require 'digest'
require_relative 'map_format'
require_relative 'maps'
require_relative 'presents'
require_relative '../game_session_content'

module GameRoomDeathmatch
  module CustomMaps
    MAX_CELLS = 65_536
    MAX_COMPRESSED_BYTES = 3072
    MAX_INFLATED_BYTES = 2 * 1024 * 1024
    MAX_LINE_BYTES = 256
    MAX_TAIL_LINES = 4096
    # At most 64 bytes of door bits alongside the eight-player snapshot. DAT
    # -1 cells are implicit doors too, however small their compressed map is.
    MAX_DOORS = 256
    Error = Class.new(ArgumentError)
    Entry = Struct.new(:id, :name, :payload, :compressed_bytes, :minimum, :maximum, :error, keyword_init: true)
    module_function

    def custom?(id)
      id.is_a?(String) && id.start_with?('custom:')
    end

    def build(raw)
      data = RTRMapImporter.parse(raw, source_file: 'custom.dat')
      value = [1, data[:header], data[:tile_runs], data[:entity_lines]]
      canonical = JSON.generate(value)
      compressed = Zlib::Deflate.deflate(canonical)
      id = identity(canonical)
      entry = Entry.new(id: id, name: data[:name], payload: Base64.strict_encode64(compressed),
        compressed_bytes: compressed.bytesize, minimum: 2, maximum: 8)
      begin
        entry = describe(entry.id, entry.payload)
      rescue Error => error
        entry.error = error.message
      end
      entry
    end

    def describe(id, payload)
      map = load(id, payload)
      area = map.floor_statistics[:largest]
      maximum = [[area / 300, 2].max, 8].min
      minimum = [area <= 12_000 ? 2 : area <= 30_000 ? 3 : area <= 60_000 ? 4 : 6, maximum].min
      Entry.new(id: id, name: map.data.fetch(:name), payload: payload,
        compressed_bytes: Base64.strict_decode64(payload).bytesize, minimum: minimum, maximum: maximum)
    end

    def load(id, payload)
      raise Error, 'invalid' unless id.is_a?(String) && id.match?(/\Acustom:[a-f0-9]{32}\z/)
      canonical = inflate(payload)
      raise Error, 'identity' unless identity(canonical) == id
      value = JSON.parse(canonical)
      validate(value)
      _, header, runs, tail = value
      raw = (header + runs.flat_map { |token, count| [token] * count } + tail).join("\n") + "\n"
      data = RTRMapImporter.parse(raw, source_file: 'custom.dat')
      data[:id] = id
      map = Maps::Map.new(data)
      door_count = runs.sum { |token, count| token == '-1' ? count : 0 } + map.doors.length
      raise Error, 'doors' if door_count > MAX_DOORS
      spawns = map.spawns
      unless spawns.length == 8 && spawns.all? { |x, y| map.walkable?(x, y, 0.22) } &&
          spawns.combination(2).all? { |a, b| Math.hypot(a[0] - b[0], a[1] - b[1]) >= 0.6 }
        raise Error, 'spawns'
      end
      map
    rescue JSON::ParserError, Zlib::Error, ArgumentError => error
      raise error if error.is_a?(Error)
      raise Error, 'invalid'
    end

    def resolve(options)
      return Maps.fetch(options['map']) unless custom?(options['map'])
      load(options['map'], options[GameRoomSessionContent::OPTION_KEY])
    end

    def identity(canonical)
      'custom:' + Digest::SHA256.hexdigest(canonical)[0, 32]
    end

    def inflate(payload)
      raise Error, 'invalid' unless payload.is_a?(String) && !payload.empty?
      raise Error, 'bytes' if payload.bytesize > 4 * ((MAX_COMPRESSED_BYTES + 2) / 3)
      compressed = Base64.strict_decode64(payload)
      raise Error, 'bytes' if compressed.bytesize > MAX_COMPRESSED_BYTES
      inflater = Zlib::Inflate.new
      output = ''.b
      inflater.inflate(compressed) do |chunk|
        raise Error, 'inflated' if output.bytesize + chunk.bytesize > MAX_INFLATED_BYTES
        output << chunk
      end
      raise Error, 'invalid' unless inflater.finished? && inflater.total_in == compressed.bytesize
      output.force_encoding(Encoding::UTF_8)
      raise Error, 'invalid' unless output.valid_encoding?
      output
    ensure
      inflater&.close
    end

    def validate(value)
      raise Error, 'invalid' unless value.is_a?(Array) && value.length == 4 && value[0] == 1
      _, header, runs, tail = value
      unless lines?(header, 4) && header.length == 4 && !header[0].empty? &&
          header[1, 3].all? { |token| token.match?(/\A[0-9]{1,10}\z/) }
        raise Error, 'invalid'
      end
      width, height = header[1].to_i + 1, header[2].to_i + 1
      cells = width * height
      raise Error, 'cells' unless width <= 1001 && height <= 1001 && cells <= MAX_CELLS
      raise Error, 'invalid' unless header[3].to_i.between?(0, Presents::MAX_SLOTS)
      unless runs.is_a?(Array) && runs.length.between?(1, cells) && runs.all? do |run|
          run.is_a?(Array) && run.length == 2 && line?(run[0]) &&
            run[1].is_a?(Integer) && run[1].between?(1, cells)
        end && runs.sum { |run| run[1] } == cells && lines?(tail, MAX_TAIL_LINES)
        raise Error, 'invalid'
      end
    end

    def lines?(lines, maximum)
      lines.is_a?(Array) && lines.length <= maximum && lines.all? { |line| line?(line) }
    end

    def line?(line)
      line.is_a?(String) && line.bytesize <= MAX_LINE_BYTES && line.valid_encoding? && !line.match?(/[\r\n\x00]/)
    end
  end
end
