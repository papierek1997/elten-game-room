require 'digest'
require 'fileutils'
require 'tempfile'
require 'thread'
require_relative 'game_music_manifest'

class GameRoomMusicPack
  HOST = 'raw.githubusercontent.com'.freeze
  VERSION = 'v1'.freeze
  REMOTE_PATH = "/papierek1997/elten-game-room/main/optional/game-music/#{VERSION}".freeze
  TOTAL_BYTES = GameRoomMusicManifest::FILES.values.sum(&:first)

  def initialize(directory)
    @directory = directory
    @lock = Mutex.new
  end

  def installed?
    @installed = GameRoomMusicManifest::FILES.all? do |name, (size, _digest)|
      expected_size?(File.join(@directory, name), size)
    end
  end

  def track(game_id)
    name = "#{game_id}.opus"
    return unless GameRoomMusicManifest::FILES.key?(name)
    installed? if @installed.nil?
    return unless @installed
    File.join(@directory, name)
  end

  def install(progress, token)
    require 'net/http'
    @lock.synchronize do
      return true if installed?
      FileUtils.mkdir_p(@directory)
      completed = 0
      progress.update(completed, total: TOTAL_BYTES)
      Net::HTTP.start(HOST, 443, use_ssl: true, open_timeout: 10, read_timeout: 15) do |http|
        http.max_retries = 0
        GameRoomMusicManifest::FILES.each do |name, (size, digest)|
          token.raise_if_cancelled!
          path = File.join(@directory, name)
          unless expected_size?(path, size) && Digest::SHA256.file(path).hexdigest == digest
            fetch(http, name, path, size, digest, token) { |bytes| progress.update(completed + bytes) }
          end
          completed += size
          progress.update(completed)
        end
      end
      @installed = true
    end
  end

  private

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
