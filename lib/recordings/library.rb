require 'fileutils'
require_relative 'document'
require_relative 'prepared'
require_relative '../game_content'

module GameRoomRecordings
  # The directory, not an index of arbitrary external paths, owns the library.
  # All methods touching paths/files run on a finite background task.
  class Library
    class AccountChanged < Unavailable; end
    attr_reader :account
    def initialize(program, account:, current_account:)
      @program,@account,@current_account=program,account.to_s.downcase,current_account
    end

    def root
      check!
      @root ||= File.expand_path(@program.data_path("recordings/#{Digest::SHA256.hexdigest(@account)}"))
      FileUtils.mkdir_p(@root)
      raise Invalid,'Unsafe recording folder' if File.lstat(@root).symlink?
      @root
    end

    def list
      check!
      Dir.children(root).filter_map do |name|
        next unless %w[.json .txt].include?(File.extname(name).downcase)
        path=owned_path(name)
        next unless File.file?(path)
        begin
          meta=description(path)
          meta.merge('filename'=>name,'kind'=>File.extname(name).downcase=='.txt' ? 'text' : 'audio')
        rescue Invalid,JSON::ParserError,ArgumentError,EncodingError,Errno::EACCES
          {'filename'=>name,'kind'=>'damaged','title'=>name,'recorded_at'=>safe_file!(path).mtime.to_i,'players'=>[]}
        end
      rescue Errno::ENOENT,Errno::EACCES,Invalid
        nil # Ignore vanished, linked or non-file entries; keep the rest of the library usable.
      end.sort_by { |row| [-row['recorded_at'],row['filename']] }
    end

    def description(path)
      stat=safe_file!(path)
      raise Invalid,'The recording is too large' if stat.size>Document::MAX_BYTES
      File.open(path,'rb') do |file|
        prefix=file.gets(16_385).to_s.force_encoding(Encoding::UTF_8)
        if File.extname(path).downcase=='.txt'
          file.rewind
          header=5.times.map { file.gets(16_385).to_s }.join
          Document.text_metadata(header)
        elsif prefix.end_with?("\n") && prefix.rstrip.end_with?(',')
          Document.validate_header(JSON.parse(prefix.rstrip.delete_suffix(',')+'}',max_nesting:16)).fetch('metadata')
        else
          Document.parse(File.binread(path)).fetch('metadata')
        end
      end
    end

    def read(name)
      bytes=owned_bytes(name)
      metadata = File.extname(name).downcase=='.txt' ? Document.text_metadata(bytes) : Document.parse(bytes).fetch('metadata')
      check!
      yield metadata if block_given?
      bytes
    end

    def prepare_audio(name)
      value=Prepared.load(owned_bytes(name))
      check!
      value
    end

    def save_document(value)
      Document.validate(value)
      save_bytes(document_bytes(value),extension:'.json')
    end

    def save_text(entries,game_name:,players:[],now:Time.now)
      bytes=Document.text_header(game_name:game_name,players:players,now:now)
      entries.to_a.each do |entry|
        text=GameRoomContent.history_entry_text(entry)
        bytes << text.gsub("\n","\r\n") << "\r\n" unless text.empty?
      end
      save_bytes(bytes,extension:'.txt')
    end

    def import(path)
      extension=File.extname(path).downcase
      raise Invalid,'Unsupported recording file' unless %w[.json .txt].include?(extension)
      raise Invalid,'The recording is too large' if safe_file!(path).size>Document::MAX_BYTES
      bytes=File.binread(path)
      import_bytes(bytes,extension:extension)
    end

    def import_bytes(bytes,extension:)
      check!
      raise Invalid,'The recording is too large' if bytes.bytesize>Document::MAX_BYTES
      case extension
      when '.json' then Document.parse(bytes)
      when '.txt' then Document.text_metadata(bytes)
      else raise Invalid,'Unsupported recording file'
      end
      # Only the incoming copy needs validation. An unrelated damaged file
      # must not block recovery; preserve it rather than repairing it in place.
      existing=Dir.each_child(root).find do |name|
        File.extname(name).downcase==extension && identical_file?(name,bytes)
      end
      check!
      existing || save_bytes(bytes,extension:extension)
    end

    def delivery_state(key)
      path=delivery_path(key)
      return nil unless File.exist?(path)
      raise Invalid,'Invalid replay delivery journal' if safe_file!(path).size>32_768
      value=JSON.parse(File.binread(path),max_nesting:8)
      raise Invalid,'Invalid replay delivery journal' unless value.is_a?(Hash)
      value
    rescue JSON::ParserError
      raise Invalid,'Invalid replay delivery journal'
    end

    def write_delivery(key,value)
      raise Invalid,'Invalid replay delivery journal' unless value.is_a?(Hash) && JSON.generate(value).bytesize<=32_768
      atomic_replace(delivery_path(key),JSON.generate(value))
    end

    def export(name,directory)
      bytes=read(name)
      destination=File.expand_path(directory)
      raise Invalid,'Choose a different export folder' if destination.casecmp?(root)
      path=File.join(destination,File.basename(name))
      exclusive_write(path,bytes)
      path
    end

    def rename(name,title)
      raise Invalid,'Invalid recording title' unless Document.text?(title,512) && !title.strip.empty? && !title.match?(/[\r\n]/)
      bytes=owned_bytes(name)
      if File.extname(name).downcase=='.json'
        value=Document.parse(bytes)
        value['metadata']['title']=title
        bytes=document_bytes(value)
      else
        Document.text_metadata(bytes)
        # We validated the first three lines. Leave the line endings and
        # the potentially large body of the imported history untouched.
        first=bytes.index("\n")+1
        last=bytes.index("\n",first)
        last-=1 if bytes.getbyte(last-1)==13
        bytes[first...last]=title.b
      end
      raise Invalid,'The recording is too large' if bytes.bytesize>Document::MAX_BYTES
      atomic_replace(owned_path(name),bytes)
      name
    end

    def delete(name)
      path=owned_path(name)
      safe_file!(path)
      # A single explicitly selected owned file, never an external import path.
      File.delete(path)
      true
    end

    def current?
      !@account.empty? && @current_account.call.to_s.downcase == @account
    end

    def check!
      raise AccountChanged,'The signed-in account has changed' unless current?
    end

    private

    # Each public operation validates the bytes in the form it needs. Never
    # expose an unverified file or parse the full timeline twice to open it.
    def owned_bytes(name)
      path=owned_path(name)
      raise Invalid,'The recording is too large' if safe_file!(path).size>Document::MAX_BYTES
      bytes=File.binread(path)
      raise Invalid,'The recording is too large' if bytes.bytesize>Document::MAX_BYTES
      bytes
    end

    def document_bytes(value)
      JSON.generate(Document.header(value.fetch('metadata'))).delete_suffix('}')+",\n\"timeline\":[\n"+
        value.fetch('timeline').map { |row| JSON.generate(row) }.join(",\n")+"\n]}\n"
    end

    def identical_file?(name,bytes)
      path=owned_path(name)
      expected=safe_file!(path)
      return false unless expected.size==bytes.bytesize
      File.open(path,'rb') do |file|
        actual=file.stat
        # On Windows fstat.dev and lstat.dev may differ even for the same
        # opened file. Compare the handle with the path using the native API.
        return false unless actual.file? && actual.nlink==1 && actual.ino==expected.ino && actual.size==expected.size && File.identical?(file,path)
        offset=0
        while (part=file.read(65_536))
          return false unless part==bytes.byteslice(offset,part.bytesize)&.b
          offset+=part.bytesize
        end
        offset==bytes.bytesize
      end
    rescue Invalid,Errno::ENOENT,Errno::EACCES
      false
    end

    def delivery_path(key)
      raise Invalid,'Unsafe replay delivery key' unless /\A[0-9a-f]{64}\z/.match?(key.to_s)
      directory=File.join(root,'.delivery')
      FileUtils.mkdir_p(directory)
      raise Invalid,'Unsafe replay delivery folder' if File.lstat(directory).symlink?
      path=File.join(directory,"#{key}.json")
      safe_file!(path) if File.exist?(path) || File.symlink?(path)
      path
    end

    def owned_path(name)
      check!
      raise Invalid,'Unsafe recording name' unless name.is_a?(String) && File.basename(name)==name && !name.match?(/[\\\/\x00:]/) && name!='.' && name!='..'
      path=File.expand_path(File.join(root,name))
      raise Invalid,'Unsafe recording path' unless File.dirname(path)==root
      safe_file!(path) if File.exist?(path) || File.symlink?(path)
      path
    end

    def safe_file!(path)
      stat=File.lstat(path)
      raise Invalid,'Unsafe recording file' if stat.symlink? || !stat.file? || stat.nlink>1
      stat
    end

    def save_bytes(bytes,extension:)
      raise Invalid,'The recording is too large' if bytes.bytesize>Document::MAX_BYTES
      raise Invalid,'Unsupported recording file' unless %w[.json .txt].include?(extension)
      name="recording-#{SecureRandom.uuid}#{extension}"
      path=owned_path(name)
      atomic_replace(path,bytes)
      name
    end

    def atomic_replace(path,bytes)
      check!
      temp=path+".#{SecureRandom.hex(8)}.tmp"
      exclusive_write(temp,bytes)
      created=true
      check!
      File.rename(temp,path)
      created=false
    ensure
      File.delete(temp) if created && File.file?(temp)
    end

    def exclusive_write(path,bytes)
      created=false
      File.open(path,File::WRONLY|File::CREAT|File::EXCL|File::BINARY,0o600) do |file|
        created=true
        file.write(bytes)
        file.flush
        file.fsync
      end
    rescue Exception
      File.delete(path) if created && File.file?(path)
      raise
    end
  end
end
