require 'digest'
require 'fileutils'
require 'json'
require 'tempfile'
require 'thread'
require_relative 'game_music_manifest'

class GameRoomMusicPack
  HOST = 'raw.githubusercontent.com'.freeze
  VERSION = 'v1'.freeze
  REMOTE_PATH = "/papierek1997/elten-game-room/main/optional/game-music/#{VERSION}".freeze
  TOTAL_BYTES = GameRoomMusicManifest::FILES.values.sum(&:first)
  RECEIPT = '.verified-v1.json'.freeze
  REMOVING = '.removing-v1.json'.freeze
  MANIFEST_ID = Digest::SHA256.hexdigest(GameRoomMusicManifest::FILES.values.map(&:last).join).freeze

  def initialize(directory)
    @directory = directory
    @lock = Mutex.new
  end

  def installed?
    return @installed unless @installed.nil?
    mark = JSON.parse(File.binread(File.join(@directory, RECEIPT), 32_768))
    @installed = mark.is_a?(Hash) && mark['manifest'] == MANIFEST_ID && mark['files'] == file_stamps
  rescue SystemCallError, IOError, JSON::ParserError
    @installed = false
  end

  def track(game_id)
    name = "#{GameRoomMusicManifest::SHARED_TRACKS.fetch(game_id.to_s, game_id)}.opus"
    return unless GameRoomMusicManifest::FILES.key?(name)
    return unless installed?
    File.join(@directory, name)
  end

  # Only the management UI calls this. Verified tracks from a cancelled first
  # download can be resumed OR removed, but must never become playable yet.
  def management_state
    return :installed if installed?
    return :absent unless File.directory?(@directory)
    return :removing if File.file?(File.join(@directory, REMOVING))
    return :partial if GameRoomMusicManifest::FILES.any? { |name, _| File.file?(File.join(@directory, name)) }
    :absent
  end

  def owns_track?(path)
    name = File.basename(path).downcase
    GameRoomMusicManifest::FILES.key?(name) && File.identical?(path, File.join(@directory, name))
  end

  def install(progress, token)
    require 'net/http'
    @lock.synchronize do
      FileUtils.mkdir_p(@directory)
      completed = 0
      progress.update(completed, total: TOTAL_BYTES)
      missing = GameRoomMusicManifest::FILES.reject do |name, (size, digest)|
        token.raise_if_cancelled!
        path = File.join(@directory, name)
        next false unless expected_size?(path, size) && Digest::SHA256.file(path).hexdigest == digest
        completed += size
        progress.update(completed)
        true
      end
      unless missing.empty?
        @installed = false
        Net::HTTP.start(HOST, 443, use_ssl: true, open_timeout: 10, read_timeout: 15) do |http|
          http.max_retries = 0
          missing.each do |name, (size, digest)|
            token.raise_if_cancelled!
            fetch(http, name, File.join(@directory, name), size, digest, token) do |bytes|
              progress.update(completed + bytes)
            end
            completed += size
            progress.update(completed)
          end
        end
      end
      token.raise_if_cancelled!
      write_receipt
      unlink_if_present(REMOVING)
      @installed = true
      missing.empty? ? :installed : :downloaded
    end
  end

  def remove
    @lock.synchronize do
      @installed = false
      begin
        File.rename(File.join(@directory, RECEIPT), File.join(@directory, REMOVING))
      rescue Errno::ENOENT
        # A retry starts with the marker from the first attempt.
      end
      GameRoomMusicManifest::FILES.each_key { |name| unlink_if_present(name) }
      unlink_if_present(REMOVING)
    ensure
      @installed = nil
    end
  end

  private

  def unlink_if_present(name)
    File.unlink(File.join(@directory, name))
  rescue Errno::ENOENT
    nil
  end

  # Read once on first use; timers and paddle movement never hash or stat a music library.
  def file_stamps
    GameRoomMusicManifest::FILES.to_h do |name, _entry|
      stat = File.stat(File.join(@directory, name))
      [name, [stat.size, stat.mtime.to_i, stat.mtime.nsec]]
    end
  end

  def write_receipt
    Tempfile.create(['verified-', '.part'], @directory, binmode: true) do |file|
      file.write(JSON.generate('manifest'=>MANIFEST_ID, 'files'=>file_stamps))
      file.close
      File.rename(file.path, File.join(@directory, RECEIPT))
    end
  end

  def expected_size?(path, size)
    File.file?(path) && File.size(path) == size
  rescue Errno::ENOENT
    false
  end

  def fetch(http, name, path, size, digest, token)
    request = Net::HTTP::Get.new("#{REMOTE_PATH}/#{name}", 'Accept-Encoding' => 'identity')
    Tempfile.create(['download-', '.part'], @directory, binmode: true) do |file|
      received = 0
      checksum = Digest::SHA256.new
      http.request(request) do |response|
        raise IOError, "Game music download returned HTTP #{response.code}" unless response.code == '200'
        response.read_body do |chunk|
          token.raise_if_cancelled!
          received += chunk.bytesize
          raise IOError, "Game music file is too large: #{name}" if received > size
          checksum.update(chunk)
          file.write(chunk)
          yield received
        end
      end
      raise IOError, "Game music checksum mismatch: #{name}" unless received == size && checksum.hexdigest == digest
      token.raise_if_cancelled!
      file.close
      File.rename(file.path, path)
    end
  end
end
