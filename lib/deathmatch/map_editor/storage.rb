require 'fileutils'
require 'tempfile'
require_relative 'document'

module GameRoomDeathmatch
  module MapEditor
    class Storage
      attr_reader :root

      def initialize(program, checkpoint: nil)
        data_path = program.data_path.to_s
        raise IOError, 'Missing application data directory' if data_path.empty?
        @root = File.expand_path(File.join(data_path, 'rtr_maps'))
        @checkpoint = checkpoint
      end

      def paths
        return [] unless File.directory?(@root)
        Dir.children(@root).sort.filter_map do |name|
          path = File.join(@root, name)
          path if File.extname(name).downcase == '.dat' && File.file?(path) && !File.symlink?(path)
        end
      end

      def local?(path)
        File.dirname(File.expand_path(path)) == @root && !File.symlink?(path)
      end

      def load(path)
        raw = File.open(path, 'rb') { |file| file.read(Document::MAX_BYTES + 1) || ''.b }
        Document.parse(raw, source_file: File.basename(path))
      end

      def save(document, path: nil)
        FileUtils.mkdir_p(@root)
        File.open(File.join(@root, '.editor.lock'), File::RDWR | File::CREAT, 0o600) do |lock|
          lock.flock(File::LOCK_EX)
          target = path ? checked_target(path) : unused_path(document.name)
          atomic_save(document, target)
          document.mark_saved
          target
        ensure
          lock.flock(File::LOCK_UN)
        end
      end

      private

      def checked_target(path)
        target = File.expand_path(path)
        raise Error.new(:path) unless local?(target) && File.extname(target).downcase == '.dat'
        raise Error.new(:path) if File.symlink?(target + '.bak')
        target
      end

      def unused_path(name)
        base = name.gsub(/[\x00-\x1f\\\/:*?"<>|]/, '_').gsub(/[. ]+\z/, '')[0, 80]
        base = 'map' if base.empty? || base.match?(/\A(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|\z)/i)
        index = 0
        loop do
          path = File.join(@root, base + (index.zero? ? '' : "-#{index}") + '.dat')
          return checked_target(path) unless File.exist?(path) || File.symlink?(path)
          index += 1
        end
      end

      def atomic_save(document, target)
        raw = document.serialize
        with_temp(raw) do |temp|
          checkpoint(:written, target)
          verified = File.binread(temp.path)
          parsed = Document.parse(verified)
          raise IOError, 'Map verification failed' unless verified == raw && parsed.serialize == raw
          Maps::Map.new(RTRMapImporter.parse(verified, source_file: 'editor.dat'))
          checkpoint(:verified, target)
          if File.file?(target)
            with_temp(File.binread(target)) { |backup| File.rename(backup.path, target + '.bak') }
          end
          checkpoint(:backed_up, target)
          File.rename(temp.path, target)
          checkpoint(:renamed, target)
        end
      end

      def with_temp(raw)
        temp = Tempfile.new(['.rtr-map-', '.tmp'], @root, binmode: true)
        begin
          temp.write(raw)
          temp.flush
          temp.fsync
          temp.close
          yield temp
        ensure
          temp.close!
        end
      end

      def checkpoint(phase, target)
        @checkpoint&.call(phase, target)
      end
    end
  end
end
