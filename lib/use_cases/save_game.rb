require_relative '../network_errors'
require_relative '../invitation_identity'
require_relative '../saved_game_save_intent'
require_relative '../tournament_marker'
require_relative '../table_control'

module GameRoomUseCases
  # A save owns its freeze receipt. Failed persistence or close may release
  # only that boundary; the transport revalidates session and current owner.
  class SaveGame
    class VisitEnded < StandardError; end
    class CloseUnconfirmed < IOError; end
    class NoRoomForOwner < ArgumentError; end

    def self.required_seats(players, owner)
      players.length + (GameRoomParticipants.includes?(players, owner) ? 0 : 1)
    end

    def self.check_capacity!(players, owner)
      raise NoRoomForOwner if required_seats(players, owner) > GameRoomTableControl::MAX_SEATS
    end

    # Capture before presenting the save prompt. The login authorizes new
    # work; the still-attached original owner may undo its exact freeze.
    class OwnerVisit
      def initialize(transport, table_id, owner, valid)
        @transport, @table_id, @valid = transport, table_id, valid
        @account = GameRoomInvitationIdentity.endpoint_guard(transport: transport, user: -> { owner })
        @membership, @ownership = transport.membership_token(table_id), transport.ownership_token(table_id)
      end

      def attached?
        @membership && @ownership && @account.call && @membership.equal?(@transport.membership_token(@table_id)) &&
          @ownership.equal?(@transport.ownership_token(@table_id))
      end

      def current?; @valid.call && attached?; end
      def check!; raise VisitEnded unless current?; end
    end
    private_constant :VisitEnded

    def initialize(repository:, transport:, archives:)
      @repository, @transport, @archives = repository, transport, archives
    end

    def reconcile(intent:, id:, game:)
      @archives.call.reconcile(intent: intent, id: id, game: game)
      raise GameRoomSavedGameSaveIntent::ClosePending.new(id)
    end

    def call(table:, table_id:, session:, game:, intent: nil, tournament: nil, visit: nil, &after_save)
      GameRoomTournamentMarker.ensure_savable!(table, session, tournament: tournament)
      if intent
        return intent.with_save_attempt do
          save(table: table, table_id: table_id, session: session, game: game, intent: intent,tournament:tournament)
        end
      end
      save(table: table, table_id: table_id, session: session, game: game, tournament: tournament, visit: visit, &after_save)
    rescue VisitEnded
      false
    end

    private

    def save(table:, table_id:, session:, game:, intent: nil, tournament: nil, visit: nil)
      boundary, attempt = nil, {}
      saved_replay = nil
      round_paused = session['__round_pause'] == true
      if intent
        intent.check_context!(owner: table['owner'])
        if intent.for_source(table_id: table_id, session_id: @repository.session_id(session))
          raise GameRoomSavedGameSaveIntent::Pending, 'Existing save requires explicit reconciliation'
        end
      end
      begin
        visit&.check!
        boundary = round_paused ? @transport.freeze_game(session, round_pause: true) : @transport.freeze_game(session)
        visit&.check!
        confirmed = @repository.snapshot_for(session, force_events: true)
        raise ArgumentError, 'The room is no longer active' if confirmed == nil
        visit&.check!
        self.class.check_capacity!(@repository.players_for(confirmed.session), table["owner"])
        options = intent ? {intent: intent, boundary: boundary, attempt: attempt} : {}
        options[:tournament]=tournament if tournament
        row = @archives.call.put(game: game, table: table, snapshot: confirmed, repository: @repository,
          now: (confirmed.session['__frozen_at'] || boundary.created_at).to_i, **options) { |replay| saved_replay = replay }
      rescue StandardError
        release(session, boundary, visit) if boundary && !attempt[:hold_freeze] && !round_paused
        raise
      end
      # deactivate_table has no session/receipt CAS. Never call it for a durable
      # intent, even after readback: confirmation is not permission to close.
      raise GameRoomSavedGameSaveIntent::ClosePending.new(row.fetch('id')) if intent
      begin
        visit&.check!
        options = visit ? {owner_guard: visit.method(:current?)} : {}
        closed = @transport.deactivate_table(table_id: table_id, **options)
        raise GameRoomNetworkErrors::GamePaused, 'The saved table could not be closed' unless closed == true
      rescue StandardError => error
        release(session, boundary, visit) unless round_paused
        if GameRoomNetworkErrors.expected?(error) || error.is_a?(IOError) || error.is_a?(SystemCallError)
          raise CloseUnconfirmed, 'Archive confirmed but table closure unconfirmed'
        end
        raise
      end
      yield saved_replay if block_given?
      true
    end

    def release(session, boundary, visit)
      # Undo only our confirmed boundary on the original authenticated
      # membership. A replacement owner must never receive this cleanup.
      return if visit && !visit.attached?
      @transport.freeze_game(session, frozen: false, expected_boundary: boundary)
    rescue StandardError => error
      # This is a rollback after another failure. Losing the rollback reply
      # must not hide a confirmed write or turn uncertainty into a retry.
      raise unless GameRoomNetworkErrors.expected?(error) || error.is_a?(IOError) || error.is_a?(SystemCallError)
      Log.warning("Game save unfreeze unconfirmed: #{error.class}") if defined?(Log)
    end
  end
end
