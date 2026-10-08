require 'tmpdir'
require 'digest'
require_relative '../../lib/deathmatch/map_editor/document'
require_relative '../../lib/deathmatch/map_editor/storage'

module MapEditorTest
  Document = GameRoomDeathmatch::MapEditor::Document
  Storage = GameRoomDeathmatch::MapEditor::Storage
  @failures = 0
  @tests = 0

  def self.assert(value, message)
    raise message unless value
  end

  def self.equal(expected, actual)
    assert(expected == actual, "Expected #{expected.inspect}, got #{actual.inspect}")
  end

  def self.reject(&block)
    begin
      block.call
    rescue ArgumentError, IOError
      return true
    end
    raise 'Invalid operation was accepted'
  end

  def self.test(name)
    @tests += 1
    yield
    puts "PASS #{name}"
  rescue StandardError => error
    @failures += 1
    warn "FAIL #{name}: #{error.class}: #{error.message}\n#{error.backtrace.first(4).join("\n")}"
  end

  def self.finish
    puts "Map editor: #{@tests} tests, #{@failures} failures"
    raise 'Map editor regressions failed' unless @failures.zero?
  end

  def self.document(width = 4, height = 4)
    Document.new(name: 'Zażółć gęślą jaźń', width: width, height: height, loot: 3)
  end
end
