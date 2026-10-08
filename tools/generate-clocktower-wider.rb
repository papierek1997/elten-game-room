require_relative 'import-rtr-maps'
require_relative '../lib/deathmatch/maps_data'
require_relative '../lib/deathmatch/doors'

module ClocktowerWiderGenerator
  class Grid
    attr_reader :data, :width, :height, :doors

    def initialize(data)
      @data = data
      @width, @height, @doors = data.values_at(:width, :height, :doors)
      @tiles = data[:tile_runs].flat_map { |token, count| [token] * count }
    end

    def id = @data[:id]

    def tile_at(x, y)
      @tiles[x * @height + y] if x.between?(0, @width - 1) && y.between?(0, @height - 1)
    end

    def surface_at(x, y)
      token = tile_at(x, y)
      token.to_i if token == '-1' || token&.match?(/\A[0-9]+\z/) && token.to_i.between?(1, 36)
    end

    def solid_cell?(x, y) = surface_at(x, y).nil?
  end

  module_function

  def runs(map, axis)
    along, across = axis.zero? ? [map.width, map.height] : [map.height, map.width]
    across.times.flat_map do |cross|
      result, first = [], nil
      (0..along).each do |position|
        x, y = axis.zero? ? [position, cross] : [cross, position]
        if position < along && !map.solid_cell?(x, y)
          first ||= position
        elsif first
          result << [first, position - 1, cross]
          first = nil
        end
      end
      result
    end
  end

  def passages(map, axis)
    limit = axis.zero? ? map.width : map.height
    runs(map, axis).select do |first, last, cross|
      first > 0 && last < limit - 1 && last - first < 4 && (first..last).any? do |position|
        x, y = axis.zero? ? [position, cross] : [cross, position]
        map.surface_at(x, y).to_i > 0
      end
    end
  end

  def lines(map, axis)
    intervals = passages(map, axis).map { |first, last, _cross| [first, last] }.uniq
    ending = intervals.group_by(&:last)
    limit = axis.zero? ? map.width : map.height
    states = {0 => [0, 0, []]}
    limit.times do |position|
      next_states = {}
      states.each do |mask, cost|
        [0, 1].each do |selected|
          next_mask = ((mask << 1) | selected) & 15
          valid = ending.fetch(position, []).all? do |first, last|
            (0..last - first).sum { |offset| (next_mask >> offset) & 1 } == 1
          end
          next unless valid
          centrality = selected * intervals.sum do |first, last|
            position.between?(first, last) ? (2 * position - first - last).abs : 0
          end
          candidate = [cost[0] + selected, cost[1] + centrality, cost[2] + (selected == 1 ? [position] : [])]
          previous = next_states[next_mask]
          next_states[next_mask] = candidate if !previous || (candidate <=> previous) < 0
        end
      end
      raise "No exact one-cell widening for axis #{axis} at #{position}" if next_states.empty?
      states = next_states
    end
    states.values.min.last
  end

  def remap(position, duplicates)
    position + duplicates.count { |line| line < position }
  end

  def expand(grid, duplicates)
    grid.each_with_index.flat_map do |line, index|
      next [line] unless duplicates.include?(index)
      copy = line.each_with_index.map do |token, cross|
        next token unless token == '-1'
        next token if [index - 1, index + 1].any? { |other| other.between?(0, grid.length - 1) && grid[other][cross] == '-1' }
        after = (index + 1...grid.length).find { |other| grid[other][cross] != '-1' }
        before = (index - 1).downto(0).find { |other| grid[other][cross] != '-1' }
        grid.fetch(after || before).fetch(cross)
      end
      [line, copy]
    end
  end

  def source
    GameRoomDeathmatch::MapData::RECORDS.find { |record| record[:id] == 'rtr_clocktower' } || raise('Clocktower source missing')
  end

  def generate(source = self.source)
    raise 'Clocktower contains unhandled source warnings' unless source[:warnings].empty?
    map = Grid.new(source)
    columns, rows = lines(map, 0), lines(map, 1)
    grid = source[:tile_runs].flat_map { |token, count| [token] * count }.each_slice(map.height).to_a
    grid = expand(expand(grid, columns).transpose, rows).transpose
    connectors = widen_connectors(map, grid, columns, rows)
    width, height = grid.length, grid.first.length
    entities = source[:entities].flat_map do |entity|
      category, label = entity.values_at(:category, :label)
      x, y = remap(entity[:x], columns).to_s, remap(entity[:y], rows).to_s
      category == 6 ? [category.to_s, y, x, label] : [category.to_s, label, x, y]
    end
    header = ['clocktower wider', (width - 1).to_s, (height - 1).to_s, source[:loot_header]]
    raw = (header + grid.flatten + entities).join("\n") + "\n"
    record = RTRMapImporter.parse(raw, source_file: 'clocktower_wider.dat')
    record[:generation] = {source_id: source[:id], source_sha256: source[:source_sha256],
      columns: columns, rows: rows, widened_connectors: connectors}
    [record, columns, rows]
  end

  def widen_connectors(map, grid, columns, rows)
    connectors = []
    [0, 1].each do |axis|
      passages(map, axis).each do |first, last, cross|
        next unless first == last
        x, y = axis.zero? ? [first, cross] : [cross, first]
        target = [remap(x, columns), remap(y, rows)]
        target[axis] += 2
        raise "Connector widening would overwrite a non-wall at #{target}" unless grid[target[0]][target[1]] == '0'
        grid[target[0]][target[1]] = map.tile_at(x, y)
        connectors << target
      end
    end
    connectors
  end

  def histogram(map, include_doors: false)
    widths = Array.new(map.width * map.height) { [] }
    [0, 1].each do |axis|
      runs(map, axis).each do |first, last, cross|
        (first..last).each do |position|
          x, y = axis.zero? ? [position, cross] : [cross, position]
          widths[x * map.height + y] << last - first + 1
        end
      end
    end
    widths.each_with_index.filter_map do |values, index|
      surface = map.surface_at(*index.divmod(map.height))
      values.min if surface && (include_doors || surface > 0)
    end.tally.sort.to_h
  end

  def render(record)
    "module GameRoomDeathmatch\n  module MapData\n    CLOCKTOWER_WIDER = #{record.inspect}\n  end\nend\n"
  end
end

if $PROGRAM_NAME == __FILE__
  raise 'Usage: ruby tools/generate-clocktower-wider.rb [--write|--check]' unless ARGV.empty? || [%w[--write], %w[--check]].include?(ARGV)
  record, columns, rows = ClocktowerWiderGenerator.generate
  before = ClocktowerWiderGenerator::Grid.new(ClocktowerWiderGenerator.source)
  after = ClocktowerWiderGenerator::Grid.new(record)
  puts "Columns (original zero-based coordinates): #{columns.inspect}"
  puts "Rows (original zero-based coordinates): #{rows.inspect}"
  puts "One-cell elbow connectors expanded to three cells (new floor coordinates): #{record[:generation][:widened_connectors].inspect}"

  [before, after].each do |map|
    histogram = ClocktowerWiderGenerator.histogram(map)
    total = histogram.values.sum
    puts "#{map.id}: #{map.width}x#{map.height}; #{total} floor cells; #{GameRoomDeathmatch::Doors.new(map).definitions.length} door cells"
    puts histogram.map { |width, count| "#{width}: #{count} (#{format('%.2f', 100.0 * count / total)}%)" }.join(', ')
    puts "Including open door cells: #{ClocktowerWiderGenerator.histogram(map, include_doors: true)}"
  end
  output = File.expand_path('../lib/deathmatch/clocktower_wider_data.rb', __dir__)
  content = ClocktowerWiderGenerator.render(record)
  if ARGV == ['--write']
    File.binwrite(output, content)
  elsif ARGV == ['--check']
    raise 'Clocktower wider generated record is stale' unless File.binread(output) == content.b
  end
end
