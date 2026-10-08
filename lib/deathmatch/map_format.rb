require 'digest'

module RTRMapImporter
  module_function

  def parse(raw, source_file:)
    text = raw.dup.force_encoding(Encoding::UTF_8).sub(/\A\uFEFF/, '')
    lines = text.split(/\r\n|\n/, -1)
    lines.pop if lines.last == ''
    valid_header = text.valid_encoding? && lines.length >= 4 && !lines[0].empty? &&
      lines[1, 3].all? { |value| value.match?(/\A[0-9]+\z/) }
    raise ArgumentError, "#{source_file}: invalid or empty map header" unless valid_header
    width, height = lines[1].to_i + 1, lines[2].to_i + 1
    unless width <= 1001 && height <= 1001 && width * height <= 1_002_001
      raise ArgumentError, "#{source_file}: excessive map dimensions"
    end
    raise ArgumentError, "#{source_file}: truncated grid" if lines.length < 4 + width * height
    tiles = lines[4, width * height]
    warnings = []
    tiles.each_with_index do |token, index|
      next if token.match?(/\A[0-9]+\z/) && token.to_i <= 36 || token == '-1'
      warnings << {code: 'unsupported_tile', x: index / height, y: index % height,
        token: token, policy: 'blocked; original token retained'}
    end
    runs = []
    tiles.each do |token|
      if runs.last && runs.last[0] == token
        runs.last[1] += 1
      else
        runs << [token, 1]
      end
    end
    data = {id: 'rtr_' + File.basename(source_file, '.dat').downcase.gsub(/[^a-z0-9]+/, '_'),
      source_file: source_file, source_sha256: Digest::SHA256.hexdigest(raw),
      name: lines[0], width: width, height: height, header: lines[0, 4], warnings: warnings,
      loot_header: lines[3], tile_runs: runs, entity_lines: lines[4 + width * height..-1],
      bom: raw.b.start_with?("\xEF\xBB\xBF".b), newline: raw.include?("\r\n") ? "\r\n" : "\n",
      final_newline: raw.end_with?("\n")}
    parse_entities(data)
    data
  end

  def parse_entities(data)
    data[:entities], data[:ambient], data[:doors] = [], [], []
    lines = data[:entity_lines]
    offset = 0
    unparsed = nil
    while offset < lines.length
      record = lines[offset, 4]
      category = record[0]
      label, x, y = record[1, 3]
      y, x, label = record[1, 3] if category == '6'
      valid = record.length == 4 && %w[1 2 3 4 6].include?(category) &&
        label.match?(/\A[a-zA-Z0-9_-]+\z/) && x.match?(/\A[0-9]+\z/) && y.match?(/\A[0-9]+\z/)
      unless valid
        unless unparsed
          unparsed = {code: 'unparsed_entities', line: 5 + data[:width] * data[:height] + offset,
            tokens: [], policy: 'preserved without guessing a correction'}
          data[:warnings] << unparsed
        end
        unparsed[:tokens] << lines[offset]
        offset += 1
        next
      end
      unparsed = nil
      entity = {category: category.to_i, label: label, x: x.to_i, y: y.to_i,
        line: 5 + data[:width] * data[:height] + offset, raw: record}
      data[:entities] << entity
      if category == '4'
        data[:ambient] << entity.merge(asset: 'deathmatch_ambient_' + label.downcase,
          source: "Sounds/Entities/#{label}/loop.wav")
      elsif category == '6'
        data[:doors] << entity.merge(policy: 'door cell; dynamic state belongs to the runtime')
      end
      offset += 4
    end
  end

  def rebuild(data)
    lines = data[:header] + data[:tile_runs].flat_map { |token, count| [token] * count } + data[:entity_lines]
    text = lines.join(data[:newline]) + (data[:final_newline] ? data[:newline] : '')
    (data[:bom] ? "\xEF\xBB\xBF".b : ''.b) + text.b
  end
end
