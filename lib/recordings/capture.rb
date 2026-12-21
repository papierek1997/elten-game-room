require_relative 'document'
require_relative '../game_room_background'
require 'fileutils'

module GameRoomRecordings
  class Capture
    BATCH = 64
    QUEUE_LIMIT = 2048
    FRAME_INTERVAL = 0.04
    CACHE_GUARD = '.capture.lock'.freeze
    ROW_LIMIT = 65_536
    BYTE_LIMIT = Document::MAX_BYTES - ROW_LIMIT
    attr_reader :error

    def self.account_row!(total, length)
      raise Invalid,'Recording chunk is too large' if length + 1 > ROW_LIMIT
      total += length + 2 # Inclusive of the separator and the timeline envelope margin.
      raise Unavailable,'The recording exceeded its safe size limit' if total > BYTE_LIMIT
      total
    end

    # Chunks are immutable once published. An export leases the paths and a
    # copy of the pending suffix, never races an append to a half-written file.
    Snapshot = Struct.new(:header,:paths,:tail,:error,:owner,:lock,keyword_init:true) do
      def document
        capture=lock.synchronize { value,self.owner=owner,nil; value }
        raise Unavailable,'The recording export has already finished' unless capture
        raise Unavailable,error.message if error
        rows=[]; bytes=0
        paths.each do |path|
          raise Invalid,'Unsafe recording chunk' unless File.file?(path) && !File.symlink?(path)
          File.foreach(path) do |line|
            raise Invalid,'Recording chunk is too large' if rows.size>=Document::MAX_EVENTS
            bytes=Capture.account_row!(bytes,line.bytesize - (line.end_with?("\n") ? 1 : 0))
            rows << JSON.parse(line,max_nesting:16)
          end
        end
        # A partial or in-flight batch may not have reached a writer yet. The
        # export worker enforces exactly the same bound on this suffix.
        tail.each { |row| bytes=Capture.account_row!(bytes,JSON.generate(row).bytesize) }
        Document.validate(Document.copy(header).merge('timeline'=>rows+Document.copy(tail)))
      rescue JSON::ParserError
        raise Invalid,'The recording is damaged or unsupported'
      ensure
        capture&.release_snapshot
      end
      def close
        capture=lock.synchronize { value,self.owner=owner,nil; value }
        capture&.release_snapshot
      end
    end

    def initialize(program:, metadata:, clock:, context:, work:nil)
      @program,@meta,@clock,@context=program,Document.copy(metadata),clock,context
      @started=@clock.call
      @lock=Mutex.new
      @work=work || GameRoomBackground::Work.new(runtime:program.class.app_runtime)
      @paths,@queue,@batch=[],[],nil
      @bytes=@count=@last_t=@generation=0
      @leases=0
      @last_frame_at=-Float::INFINITY
      program.manage(self) if program.respond_to?(:manage)
    end

    # The first snapshots after opting in can still carry the previous eight
    # effects. Filter only our copy until those events leave the rolling window.
    attr_writer :skip_effects_through

    def frame(snapshot,paused:,force:false)
      return unless snapshot && !@closed && !@error
      now=@clock.call
      effects=snapshot['fx']&.last&.first
      important=force || effects!=@last_effect || paused!=@last_paused
      return if !important && now-@last_frame_at<FRAME_INTERVAL
      @last_frame_at,@last_effect,@last_paused=now,effects,paused
      if @skip_effects_through && (fx = snapshot['fx'])
        if fx.first && fx.first[0] <= @skip_effects_through
          snapshot = snapshot.merge('fx' => fx.drop_while { |event| event[0] <= @skip_effects_through })
        else
          @skip_effects_through = nil
        end
      end
      data=@context.call.merge('snapshot'=>snapshot,'paused'=>paused,'generation'=>@generation)
      add('frame',data)
    end

    def field(op,data={})
      return if @closed || @error || @finished_at
      @field_opened = true if @count.zero? && op=='start' && data.empty?
      if op=='end'
        @meta['complete_end']=true
        @finished_at=@clock.call
      end
      add('field',data.merge('op'=>op))
    end

    def confirm_opening
      @lock.synchronize { @meta['complete_start'] = true }
    end

    def awaiting_first_frame?
      return false if @error
      @meta['game']=='power_empires' ? !@field_opened : !@last_frame_at.finite?
    end

    def audio(method,args,kwargs)
      return if @closed || @error
      if method=='start_match'
        return if @match_start_recorded
        @match_start_recorded=true
      end
      kwargs=kwargs.transform_keys(&:to_s)
      kwargs['goal_at']=[kwargs['goal_at']-@started,0.0].max if kwargs['goal_at'].is_a?(Numeric)
      if method == 'reset'
        @generation += 1
        @skip_effects_through = nil
      end
      if method=='point' && kwargs['finished']==true
        @meta['complete_end']=true
        @finished_at=@clock.call
      end
      add('audio',{'method'=>method,'args'=>args,'kwargs'=>kwargs})
    end

    def pump
      return if @closed
      @last_t=[elapsed_ms,@last_t].max unless @finished_at && (@meta['game']=='power_empires' || @clock.call>@finished_at+10)
      return if @error || (!@batch && @queue.size<BATCH)
      if @batch && (outcome=@work.take)
        written,problem=outcome
        @lock.synchronize do
          if written && !problem
            @paths << written.first
            @bytes = written.last
          end
          @error=problem if problem
          @batch=nil
        end
      end
      return if @error || @batch
      batch,index,committed_bytes=nil,nil,nil
      @lock.synchronize do
        if !@batch && @queue.size>=BATCH
          batch,@queue=@queue,[]
          @batch=batch
          index=@paths.size
          committed_bytes=@bytes
        end
      end
      return unless batch
      admitted = GameRoomBackground.admit(@work) do
        allowed=@lock.synchronize { @writing=true unless @closed }
        if allowed
          directory=@cache_directory || open_cache
          path=File.join(directory,"chunk-#{index}.jsonl")
          File.open(path,File::WRONLY|File::CREAT|File::EXCL|File::BINARY,0o600) do |file|
            batch.each do |row|
              encoded=JSON.generate(row)
              committed_bytes=Capture.account_row!(committed_bytes,encoded.bytesize)
              file.write(encoded << "\n")
            end
          end
          [path,committed_bytes]
        end
      ensure
        @lock.synchronize { @writing=false }
        request_cleanup
      end
      unless admitted
        @lock.synchronize do
          # No write began. Keep the older events ahead of anything captured
          # during admission; an export still sees a single continuous suffix.
          @queue = batch.concat(@queue)
          @batch = nil
        end
      end
    rescue StandardError => problem
      @error=problem
      Log.warning("Power Games recording failed: #{problem.class}: #{problem.message}") if defined?(Log)
      nil
    end

    def snapshot
      pump
      @lock.synchronize do
        @leases+=1
        meta=Document.copy(@meta).merge('duration_ms'=>@last_t)
        if @finished_at
          meta['duration_ms']=[[@last_t,((@finished_at-@started)*1000).round+(@meta['game']=='power_empires' ? 0 : 10_000)].max,Document::MAX_DURATION].min
        end
        Snapshot.new(header:Document.header(meta),paths:@paths.dup.freeze,
          tail:Document.copy(Array(@batch)+@queue),error:@error,owner:self,lock:Mutex.new)
      end
    end

    def close
      @lock.synchronize do
        return if @closed
        @closed=true
      end
      @program.release_game_recording(self) if @program.respond_to?(:release_game_recording)
      @work.close
      request_cleanup
      @program.release(self) if @program.respond_to?(:release)
    end

    def release_snapshot
      @lock.synchronize { @leases-=1 }
      request_cleanup
    end

    # Called only by the program's finite background cleanup task. Snapshot
    # leases and a running writer must have finished before this is queued.
    def cleanup_cache
      guard=@cache_guard
      return unless guard
      directory=@cache_directory
      raise Invalid,'Unsafe recording cache' if File.lstat(directory).symlink?
      remove_guarded_cache(directory,guard)
    ensure
      guard&.close unless guard&.closed?
      @cache_guard=nil
    end

    private

    def cache_directory
      root=File.expand_path(@program.cache_path('recordings'))
      path=File.expand_path(File.join(root,@meta.fetch('id')))
      raise Invalid,'Unsafe recording cache' unless Document::UUID.match?(@meta['id']) && File.dirname(path)==root
      path
    end

    def open_cache
      directory=cache_directory
      root=File.dirname(directory)
      FileUtils.mkdir_p(root)
      raise Invalid,'Unsafe recording cache root' if File.lstat(root).symlink?
      # The UUID belongs to this capture. Never take over an existing cache.
      Dir.mkdir(directory)
      guard=File.open(File.join(directory,CACHE_GUARD),File::RDWR|File::CREAT|File::EXCL,0o600)
      unless guard.flock(File::LOCK_EX|File::LOCK_NB)
        guard.close
        raise Unavailable,'The recording cache is already in use'
      end
      @cache_directory,@cache_guard=directory,guard
      prune_stale_cache(root)
      directory
    end

    def request_cleanup
      ready=@lock.synchronize do
        if @closed && @leases.zero? && !@writing && !@cleanup_requested
          @cleanup_requested=true
        end
      end
      @program.schedule_recording_cache_cleanup(self) if ready && @program.respond_to?(:schedule_recording_cache_cleanup)
    end

    # A crashed/unloaded runtime can no longer drain its cleanup queue. Reap
    # only old, recognisable cache chunks; never library files or active writers.
    def prune_stale_cache(root)
      Dir.children(root).each do |name|
        next if name==@meta['id'] || !Document::UUID.match?(name)
        directory=File.join(root,name)
        stat=File.lstat(directory)
        next unless stat.directory? && !stat.symlink? && stat.mtime<Time.now-1800
        # Age does not prove a paused game or a pending export is dead.
        # The OS releases this separate marker after a process crash. Never
        # reap an unknown/unmarked directory or contend with a live writer.
        marker=File.join(directory,CACHE_GUARD)
        next unless safe_cache_file?(marker)
        File.open(marker,File::RDWR) do |guard|
          remove_guarded_cache(directory,guard) if guard.flock(File::LOCK_EX|File::LOCK_NB)
        end
      rescue Invalid, SystemCallError
        next # A sibling removed, changed or locked its cache. Our writer is independent.
      end
    end

    def safe_cache_file?(path)
      stat=File.lstat(path)
      stat.file? && !stat.symlink? && stat.nlink==1
    end

    def remove_guarded_cache(directory,guard)
      entries=Dir.children(directory)-[CACHE_GUARD]
      paths=entries.map do |name|
        path=File.join(directory,name)
        raise Invalid,'Unsafe recording chunk' unless /\Achunk-\d+\.jsonl\z/.match?(name) && safe_cache_file?(path)
        path
      end
      paths.each { |path| File.delete(path) }
      guard.close
      File.delete(File.join(directory,CACHE_GUARD))
      Dir.rmdir(directory)
    end

    def elapsed_ms; [[((@clock.call-@started)*1000).round,0].max,Document::MAX_DURATION].min; end
    def add(kind,data)
      # Detach the scene exactly once. JSON encoding and exact byte limits
      # belong to the chunk/export workers, never the live collision callback.
      row={'t'=>elapsed_ms,'kind'=>kind,'data'=>Document.copy(data)}
      @lock.synchronize do
        @last_t=row['t']
        @queue << row
        @count+=1
        if @queue.size>QUEUE_LIMIT || @count>Document::MAX_EVENTS
          @error=Unavailable.new('The recording exceeded its safe size limit')
        end
      end
      pump if @queue.size>=BATCH
    rescue StandardError => problem
      @error=problem
      nil
    end
  end

  # Only the presentation calls are observed. Physics, keys, network packets,
  # result publication and the original renderer remain in their current owner.
  class AudioTap
    attr_reader :audio

    def initialize(audio,client)
      @audio,@client=audio,client
    end

    def update(snapshot,viewer:,paused:false)
      @audio.update(snapshot,viewer:viewer,paused:paused).tap do
        observe { |capture| capture.frame(snapshot,paused:paused) }
      end
    end

    def feedback(snapshot,viewer:,paused:)
      @audio.feedback(snapshot,viewer:viewer,paused:paused).tap do
        observe { |capture| capture.frame(snapshot,paused:paused,force:true) }
      end
    end

    def tick
      @audio.tick.tap { observe(&:pump) }
    end

    Document::AUDIO_METHODS.each do |method|
      define_method(method) do |*args,**kwargs,&block|
        observe { |capture| capture.audio(method,args,kwargs) }
        @audio.public_send(method,*args,**kwargs,&block)
      end
    end

    def method_missing(method,*args,**kwargs,&block)
      @audio.public_send(method,*args,**kwargs,&block)
    end
    def respond_to_missing?(method,include_private=false); @audio.respond_to?(method,include_private); end
    def respond_to?(method,include_private=false)
      return @audio.respond_to?(method,include_private) if Document::AUDIO_METHODS.include?(method.to_s) || %i[feedback tick update].include?(method)
      super
    end

    private

    def observe
      return if @recording_failed
      capture=@client.recording
      yield capture if capture
    rescue StandardError=>error
      @recording_failed=true
      Log.warning("Power Games recording observer stopped: #{error.class}: #{error.message}") if defined?(Log)
    end
  end

  module CaptureClient
    def close_recording
      @recording_unavailable=true
      capture,@recording=@recording,nil
      capture&.close
    end

    def recording_enabled?; true; end

    def attach_recording
      return if @closed || @single_point || !@program.respond_to?(:create_game_recording) || !@game.recording_audio_kind
      return unless recording_enabled?
      @audio=AudioTap.new(@audio,self) unless @audio.is_a?(AudioTap)
    end

    def change_recording(turn:, snapshot:)
      return if @closed || @single_point
      if recording_enabled?
        @recording_unavailable = false
        @recording_opening = snapshot && recording_start_at(turn, snapshot['goal'])
        attach_recording
        last_effect = snapshot&.dig('fx')&.last&.first
        recording&.skip_effects_through = last_effect if last_effect
      elsif @audio.is_a?(AudioTap)
        @audio = @audio.audio
        close_recording
      end
    end

    def recording
      return @recording if @recording
      return if @recording_unavailable || !recording_enabled?
      return unless @replay && @players && @program.respond_to?(:create_game_recording) && !@single_point
      @recording=@program.create_game_recording(@game,players:@players,options:@replay.state[:options],
        viewer:@viewer,complete_start:recording_opening == :complete,clock:@clock,context:method(:recording_context))
    rescue StandardError=>error
      @recording_unavailable=true
      Log.warning("Power Games recording unavailable: #{error.class}: #{error.message}") if defined?(Log)
      nil
    end

    # A spectator can arrive after the serve while the durable score is
    # still 0:0. Only their first accepted owner frame tells us whether
    # they saw the opening. A later rally or reconnect cannot promote it.
    def recording_observer_sync(turn, goal)
      return unless @audio.is_a?(AudioTap) && recording_opening == :awaiting_owner
      @recording_opening = recording_start_at(turn, goal)
      @recording&.confirm_opening if @recording_opening == :complete
    end

    def recording_start_at(turn, goal)
      @replay.state[:rally].zero? && turn == 0 && goal.nil? ? :complete : :partial
    end
    private :recording_start_at

    def recording_opening
      @recording_opening ||= if @replay.state[:rally].to_i != 0
        :partial
      elsif @side.nil? && !host?
        :awaiting_owner
      else
        :complete
      end
    end
    private :recording_opening

    def recording_context
      state=@replay&.state || {}
      {'rally'=>state[:rally].to_i,'scores'=>state[:scores] || [0,0], 'sets'=>state[:sets] || [0,0],
        'set_number'=>state[:set_number] || 1,
        'players'=>@players.map { |player| GameRoomContent.utf8(GameRoomParticipants.display_name(player)) },
        'teams'=>@teams || [0,1]}
    end
  end
end
