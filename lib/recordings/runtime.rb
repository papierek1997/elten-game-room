require_relative 'library'
require_relative 'capture'
require_relative 'player'
require_relative 'renderer'
require_relative 'ui'

module GameRoomRecordings
  # Capture writers and snapshot leases can finish after their game form has
  # closed. The existing extension tick drains their requests across all forms.
  class CacheCleanup
    def initialize(&build_work)
      @build_work = build_work
      @lock, @pump, @pending = Mutex.new, Mutex.new, []
    end

    def enqueue(capture)
      @lock.synchronize { @pending << capture }
    end

    def tick
      return unless @pump.try_lock
      begin
        if @work
          outcome = @work.take
          warn_failure(outcome[1]) if outcome && outcome[1]
          return if @work.busy?
        end
        batch = @lock.synchronize { @pending.first(16) unless @pending.empty? }
        unless batch
          @work&.close
          @work = nil
          return
        end
        @work ||= @build_work.call
        accepted = GameRoomBackground.admit(@work) do
          batch.each do |capture|
            begin
              capture.cleanup_cache
            rescue Invalid, IOError, SystemCallError => e
              warn_failure(e)
            end
          end
        end
        @lock.synchronize { @pending.shift(batch.size) } if accepted
      ensure
        @pump.unlock
      end
    end

    private

    def warn_failure(error)
      Log.warning("Power Games recording cache cleanup failed: #{error.class}") if defined?(Log)
    end
  end

  module Runtime
    using GameRoomLocalization::Translations

    def self.included(host)
      cleanup = CacheCleanup.new { GameRoomBackground::Work.new(runtime: host.app_runtime) }
      host.define_singleton_method(:recording_cache_cleanup) { cleanup }
    end

    def recording_library
      return @recording_library if @recording_library&.current?
      account=Session.name.to_s.downcase
      valid=GameRoomUI.login_scope(self,user:account)
      @recording_library=Library.new(self,account:account,current_account:-> { account if valid.call })
    end

    def create_game_recording(game,players:,options:,viewer:,complete_start:,clock:,context:)
      return unless game.recording_audio_kind
      @current_audio_recording&.first&.close
      library=recording_library
      names=players.map { |player| GameRoomContent.utf8(GameRoomParticipants.display_name(player)) }
      meta=Document.metadata(game:game.recording_audio_kind,game_name:GameRoomContent.utf8(game.name),
        players:names,options:options || {},build:self.class.app_runtime&.manifest&.build_id,seat:players.index { |name| name.casecmp?(viewer.to_s) },complete_start:complete_start)
      capture=Capture.new(program:self,metadata:meta,clock:clock,context:context)
      @current_audio_recording=[capture,library]
      capture
    end

    def release_game_recording(capture)
      @current_audio_recording=nil if @current_audio_recording&.first.equal?(capture)
    end

    def schedule_recording_cache_cleanup(capture)
      self.class.recording_cache_cleanup.enqueue(capture)
    end

    def save_audio_history(client)
      if client.respond_to?(:recording_enabled?) && !client.recording_enabled?
        alert(_("Replay recording is off. Press Ctrl+P to enable it."))
        return false
      end
      capture=client&.recording
      current,library=@current_audio_recording
      return false if capture && (!capture.equal?(current) || !library.current?)
      unless capture && !capture.awaiting_first_frame?
        alert(_("The recording is not available yet."))
        return false
      end
      snapshot=capture.snapshot
      return false unless save_to_recording_library(library, _("Saving replay")) { library.save_document(snapshot.document) }
      alert(_("The replay has been added to Histories and replays."))
      true
    ensure
      snapshot&.close
    end

    def show_saved_games
      valid=GameRoomUI.login_scope(self)
      while valid.call
        choice=select_saved_game_item([_("Histories and replays"),_("Games to resume")],_("Saved games"),valid:valid)
        return if choice.nil? || !valid.call
        choice.zero? ? show_recording_library : show_resumable_games
      end
    end

    def show_recording_library
      UI.new(self).library
    end

    def recording_task(title,library:)
      return unless library.current?
      result = run_network_task(title,ui: :none) do
        library.check!
        yield
      end
      result if library.current?
    rescue Library::AccountChanged
      nil # The former account's operation is not a notification for the new user.
    rescue UserMessage=>error
      alert(GameRoomContent.utf8(error.message)) if library.current?
      nil
    rescue Invalid,Unavailable,JSON::ParserError,IOError,SystemCallError,EncodingError => error
      Log.warning("Power Games recording operation failed: #{error.class}: #{error.message}") if defined?(Log)
      alert(_("The history or replay could not be opened or saved. The existing files have not been removed.")) if library.current?
      nil
    end

    def save_to_recording_library(library, title)
      # Bind the directory to the person who pressed Save, before a worker can
      # start under a different login. An already committed file stays theirs.
      recording_task(title, library: library) { yield }
    end

    def recording_audio(metadata,clock:)
      if metadata['game']=='axel_pong'
        require_relative '../axel_pong/audio'
        audio=GameRoomPong::Audio.new(self,clock:clock)
        audio.load
        audio.prepare_players(metadata['players'].length)
        Renderer.new(audio)
      elsif metadata['game']=='audio_ball'
        require_relative '../audio_ball/audio'
        Renderer.new(GameRoomAudioBall::Audio.new(self,clock:clock))
      else
        raise Invalid,'Unsupported audio recording'
      end
    end
  end
end
