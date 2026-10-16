require 'json'
require 'digest'
require 'fileutils'
require_relative 'progression_store'

module GameRoomDeathmatch
  # Called by the managed worker only. A stable file lock protects concurrent
  # runtimes; a failed or unacknowledged server insert remains in this outbox.
  class ProgressionOutbox
    LIMIT = 4096
    def initialize(program, account:, app_uuid:)
      @program, @account, @app_uuid = program, account.downcase, app_uuid
    end

    def merge(rows)
      access do |document|
        values = document.fetch('rows').to_h { |row| [row.fetch('event_key'), row] }
        rows.each do |row|
          validate(row)
          old = values[row['event_key']]
          raise IOError, 'Conflicting pending Deathmatch reward' if old && old != row
          values[row['event_key']] = row
        end
        raise IOError, 'Deathmatch reward outbox full' if values.length > LIMIT
        document['rows'] = values.values
      end.fetch('rows')
    end

    def acknowledge(keys)
      access { |document| document['rows'].reject! { |row| keys.include?(row['event_key']) } }
    end

    private

    def validate(row)
      raise IOError, 'Invalid pending Deathmatch reward' unless row.is_a?(Hash) &&
        ProgressionLedger.valid?(row.merge('__id' => 1)) && row.keys.sort == ProgressionStore::FIELDS.sort
    end

    def access
      unless @path
        root = @program.data_path.to_s
        raise IOError, 'Missing application data directory' if root.empty?
        directory = File.join(root, 'deathmatch-progression')
        FileUtils.mkdir_p(directory)
        key = Digest::SHA256.hexdigest([@app_uuid, @account].join("\0"))
        @path = File.join(directory, "#{key}.json")
      end
      File.open("#{@path}.lock", File::RDWR | File::CREAT, 0o600) do |lock|
        raise IOError, 'Cannot lock Deathmatch reward outbox' unless lock.flock(File::LOCK_EX)
        begin
          document = if File.exist?(@path)
            raise IOError, 'Oversized Deathmatch reward outbox' if File.size(@path) > 12_582_912
            JSON.parse(File.binread(@path))
          else
            {'version' => 1, 'account' => @account, 'app_uuid' => @app_uuid, 'rows' => []}
          end
          raise IOError, 'Wrong Deathmatch reward outbox' unless document.is_a?(Hash) && document['version'] == 1 &&
            document['account'] == @account && document['app_uuid'] == @app_uuid && document['rows'].is_a?(Array) &&
            document['rows'].length <= LIMIT
          document['rows'].each { |row| validate(row) }
          previous = JSON.generate(document)
          yield document
          payload = JSON.generate(document)
          if payload != previous || !File.exist?(@path)
            temporary = "#{@path}.tmp-#{$$}-#{Thread.current.object_id}"
            begin
              File.open(temporary, 'wb', 0o600) { |file| file.write(payload); file.flush; file.fsync }
              File.rename(temporary, @path)
            ensure
              File.delete(temporary) if File.exist?(temporary)
            end
          end
          document
        ensure
          lock.flock(File::LOCK_UN)
        end
      end
    end
  end
end
