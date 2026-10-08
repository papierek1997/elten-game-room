require 'json'
require 'fileutils'
require 'thread'
require 'time'
require 'digest'
require_relative 'match_log_report'

module GameRoomDeathmatch
  class MatchLogStorage
    FLUSH_INTERVAL = 60.0
    attr_reader :error, :path

    def initialize(program, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @program, @clock, @mutex = program, clock, Mutex.new
      @condition = ConditionVariable.new
      @next_flush_at = @clock.call + FLUSH_INTERVAL
    end

    def submit(document, periodic: false)
      @mutex.synchronize do
        @immediate = !periodic || @pending && @immediate
        @pending = document
        @pending_at = @clock.call
        @condition.broadcast
        @worker ||= Thread.new { work }
      end
    rescue StandardError => error
      failed(error)
    end

    def wait
      @mutex.synchronize { @worker }&.join
    end

    def cancel
      @mutex.synchronize do
        @pending = nil
        @condition.broadcast
      end
    end

    private

    def work
      loop do
        document = next_document
        break unless document
        begin
          write(JSON.parse(JSON.generate(document)))
        rescue StandardError => error
          failed(error)
        end
      end
    end

    def next_document
      @mutex.synchronize do
        while @pending && !@immediate
          remaining = @next_flush_at - @clock.call
          break if remaining <= 0
          wait_for_flush(remaining)
        end
        document, @pending = @pending, nil
        unless document
          @worker = nil
          return nil
        end
        now = @clock.call
        if document.dig('header', 'flush_reason') == 'periodic'
          document['header']['duration_seconds'] += now - @pending_at
        end
        @next_flush_at = now + FLUSH_INTERVAL
        document
      end
    end

    def wait_for_flush(seconds)
      @condition.wait(@mutex, seconds)
    end

    def write(document)
      match = document.fetch('header').fetch('match_id')
      raise ArgumentError, 'Invalid match log identifier' unless match.match?(/\A[0-9a-f]{24}\z/)
      unless @root
        data_path = @program.data_path.to_s
        raise IOError, 'Missing application data directory' if data_path.empty?
        account = Digest::SHA256.hexdigest(document.fetch('header').fetch('viewer').downcase)[0, 16]
        @root = File.join(data_path, 'deathmatch-logs', account)
      end
      locks = File.join(@root, '.locks')
      FileUtils.mkdir_p(locks)
      File.open(File.join(locks, "#{match}.lock"), File::RDWR | File::CREAT, 0o600) do |lock|
        raise IOError, 'Cannot lock match log' unless lock.flock(File::LOCK_EX)
        date = Time.iso8601(document.fetch('header').fetch('observed_start_at')).utc.strftime('%Y%m%d-%H%M%S')
        @path = Dir.glob(File.join(@root, "*-#{match}.json")).sort.first || File.join(@root, "#{date}-#{match}.json")
        document = merge_previous(document) if File.file?(@path)
        atomic_write(@path, JSON.generate(document).encode(Encoding::UTF_8))
        atomic_write(@path.sub(/\.json\z/, '.txt'), MatchLogReport.new(document).text.encode(Encoding::UTF_8))
      end
      @error = nil
    end

    def merge_previous(document)
      raise IOError, 'Oversized match log' if File.size(@path) > 16_777_216
      previous = JSON.parse(File.binread(@path))
      raise IOError, 'Match log account mismatch' unless previous.dig('header', 'viewer').casecmp?(document.dig('header', 'viewer'))
      if previous.dig('header', 'saved_at').to_s > document.dig('header', 'saved_at').to_s
        document, previous = previous, document
      end
      old = previous.fetch('events').to_h { |event| [event['event_id'], event] }
      document['events'].each do |event|
        before = old[event['event_id']]
        if before && before.values_at('actor', 'action', 'value') == event.values_at('actor', 'action', 'value')
          event['host'] ||= before['host']
        end
      end
      observations = previous.fetch('host_observations', {}).merge(document['host_observations'])
      document['coverage']['host_observation_cap_hit'] = true if observations.length > 64 || previous.dig('coverage', 'host_observation_cap_hit')
      document['host_observations'] = observations.to_a.last(64).to_h
      document['header']['first_observed_at'] = previous.dig('header', 'first_observed_at') || previous.dig('header', 'observed_start_at')
      document
    end

    def atomic_write(path, text)
      temporary = "#{path}.tmp-#{$$}-#{Thread.current.object_id}"
      begin
        File.open(temporary, 'wb', 0o600) { |file| file.write(text); file.flush; file.fsync }
        File.rename(temporary, path)
      ensure
        File.delete(temporary) if File.exist?(temporary)
      end
    end

    def failed(error)
      @error = error.class.name
      Log.warning("Deathmatch match log: #{@error}") if defined?(Log)
    rescue StandardError
      nil
    end
  end
end
