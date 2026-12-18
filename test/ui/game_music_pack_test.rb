require 'net/http'
require 'tmpdir'
require_relative '../../lib/game_music_pack'
require_relative '../../tools/support/release_files'

root = File.expand_path('../..', __dir__)
relative = "optional/game-music/#{GameRoomMusicPack::VERSION}"
source = File.join(root, relative)
files = GameRoomMusicManifest::FILES
raise 'Soundtrack manifest and directory differ' unless Dir.children(source).sort == files.keys.sort
bundled = files.keys.any? do |name|
  GameRoomReleaseFiles.allowed?("#{relative}/#{name}")
end
raise 'Optional files are eligible for the installer' if bundled
files.each do |name, (size, digest)|
  path = File.join(source, name)
  raise "Wrong published data for #{name}" unless File.size(path) == size && Digest::SHA256.file(path).hexdigest == digest
end

class FixtureResponse
  def initialize(path, corrupt)
    @path, @corrupt = path, corrupt
  end

  def code; '200'; end

  def read_body
    File.open(@path, 'rb') do |file|
      while (chunk = file.read(64 * 1024))
        chunk.setbyte(0, chunk.getbyte(0) ^ 1) if @corrupt
        yield chunk
      end
    end
  end
end

class FixtureHTTP
  attr_accessor :max_retries, :corrupt
  attr_reader :requests

  def initialize(source)
    @source = source
    @requests = []
  end

  def request(request)
    name = File.basename(request.path)
    raise 'Unexpected download path' unless request.path == "#{GameRoomMusicPack::REMOTE_PATH}/#{name}"
    @requests << name
    yield FixtureResponse.new(File.join(@source, name), name == corrupt)
  end
end

http = FixtureHTTP.new(source)
Net::HTTP.define_singleton_method(:start) do |host, port, use_ssl:, **_options, &stream|
  raise 'Downloads must use HTTPS' unless host == 'raw.githubusercontent.com' && port == 443 && use_ssl
  stream.call(http)
end

progress = Object.new
last_progress = nil
progress.define_singleton_method(:update) { |bytes, **_options| last_progress = bytes }
token = Object.new
cancel_after = files.values.first.first + 1
cancelled = Class.new(StandardError)
token.define_singleton_method(:raise_if_cancelled!) do
  raise cancelled if cancel_after && last_progress && last_progress >= cancel_after
end

Dir.mktmpdir do |directory|
  pack = GameRoomMusicPack.new(directory)
  begin
    pack.install(progress, token)
    raise 'Download ignored cancellation'
  rescue cancelled
    raise 'A partial pack was offered to the player' if pack.track('uno')
    raise 'Cancellation published a partial file' unless Dir.children(directory) == [files.keys.first]
    raise 'A restarted client cannot manage the verified part of a cancelled download' unless GameRoomMusicPack.new(directory).management_state == :partial
  end

  cancel_after = nil
  http.requests.clear
  http.corrupt = files.keys[1]
  begin
    pack.install(progress, token)
    raise 'Download accepted corrupt bytes'
  rescue IOError => error
    raise unless error.message.include?('checksum mismatch')
    raise 'A corrupt file was published' if File.exist?(File.join(directory, http.corrupt))
  end

  http.requests.clear
  http.corrupt = nil
  raise 'Initial download lost its completion status' unless pack.install(progress, token) == :downloaded
  raise 'Retry downloaded a verified file again' unless http.requests == files.keys.drop(1)
  raise 'Download failed to report completion' unless last_progress == GameRoomMusicPack::TOTAL_BYTES
  raise 'Fresh runtime could not find downloaded music' unless GameRoomMusicPack.new(directory).track('uno') == File.join(directory, 'uno.opus')
  raise 'Unknown games must not select arbitrary paths' if pack.track('../uno')
  raise 'A variant does not play its related track' unless pack.track('ludo_two_gates') == File.join(directory, 'ludo.opus')
  http.requests.clear
  raise 'Verification redownloaded valid tracks' unless pack.install(progress, token) == :installed && http.requests.empty?
  path = File.join(directory, 'uno.opus')
  stamp = File.mtime(path)
  File.open(path, 'r+b') { |f| byte = f.read(1).getbyte(0); f.rewind; f.write([byte ^ 1].pack('C')) }
  File.utime(stamp + 2, stamp + 2, path)
  raise 'A modified pack was offered by a fresh runtime' if GameRoomMusicPack.new(directory).track('uno')
  raise 'Manual download did not repair just the corrupt track' unless pack.install(progress, token) == :downloaded && http.requests == ['uno.opus']
  raise 'Repair left corrupt bytes' unless Digest::SHA256.file(path).hexdigest == files.fetch('uno.opus').last

  local_music = File.join(directory, 'my-background.opus')
  File.binwrite(local_music, 'user file')
  raise 'Custom selection of a pack file was not recognized' unless pack.owns_track?(path) && !pack.owns_track?(local_music)
  blocked = File.join(directory, files.keys.last)
  File.unlink(blocked)
  Dir.mkdir(blocked)
  begin
    pack.remove
    raise 'Partial removal was reported as complete'
  rescue SystemCallError
    retry_pack = GameRoomMusicPack.new(directory)
    raise 'Incomplete removal cannot be retried after restart' unless retry_pack.management_state == :removing && !retry_pack.installed?
  end
  Dir.rmdir(blocked)
  pack.remove
  raise 'Removal action remained after a successful retry' unless pack.management_state == :absent
  raise 'Removed pack remained active' if pack.track('uno') || GameRoomMusicPack.new(directory).installed?
  raise 'Removal left pack files or deleted unrelated data' unless Dir.children(directory) == [File.basename(local_music)] &&
    File.binread(local_music) == 'user file'
  pack.remove
  http.requests.clear
  raise 'Removed pack cannot be downloaded again' unless pack.install(progress, token) == :downloaded && http.requests == files.keys
end

puts 'Game soundtracks: integrity, partial download retry, removal and reinstall passed.'
