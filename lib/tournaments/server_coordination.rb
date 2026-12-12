require_relative 'server_workspace'
require_relative 'proposal_notice'
require_relative 'tournament_start_notice'
require_relative 'phase_description'
require_relative '../game_room_background'

module GameRoomTournaments
  # Finite directory/result work. Ordinary table invitations need no readiness
  # records, participant reservations or renewal timer.
  class ServerCoordination
    TYPE='game_room.tournament_changed'.freeze
    Data=Publication::Data
    LIMIT=64
    attr_reader :last_error

    def self.reference(value)
      value=Data.copy(value,max_bytes:512,max_nodes:8,max_depth:2)
      raise Publication::Invalid,:invalid_coordination_reference unless value.is_a?(Hash) && value.keys.sort==%w[author publication_key]
      value['author']=Data.account(value['author']).downcase
      Data.key!(value['publication_key'])
      Data.freeze_tree(value)
    end

    def initialize(workspace:,user:,clock:,worker:,wake:,started:->(_reference){},finished:->(_reference){},phase_finished:->(_reference,_phase_id){},partners_changed:->(_reference,_change){})
      @workspace,@user,@clock,@worker,@wake,@started=workspace,user,clock,worker,wake,started
      @finished=finished
      @phase_finished=phase_finished
      @partners_changed=partners_changed
      @announced_partners={}
      @owner=Data.account(user.call).downcase
      @lock=Mutex.new
      @pending,@deadlines={}, {}
      @due={}
      @next_deadline=nil
      @prefer_timed=false
      @view_revisions,@view_values={},{}
      @observed_references={}
      @view_sequence=0
      @active_job=@retry_job=nil
      @started_references={}
      @finished_references={}
      @announced_phases={}
      @failures=0
      @retry_at=0
      @closed=false
    end

    def changed(reference,broadcast:false,sender:nil)
      reference=self.class.reference(reference)
      sender=Data.account(sender).downcase if sender
      @lock.synchronize do
        return false if @closed || @pending.size>=LIMIT && !@pending.key?(reference)
        prior=@pending[reference]
        @pending[reference]={broadcast:broadcast || prior&.fetch(:broadcast,false),sender:sender || prior&.fetch(:sender,nil),timed:false}
      end
      true
    end

    def bootstrap
      @lock.synchronize{@bootstrap=true unless @closed}
    end

    def view_revision(reference)
      @lock.synchronize{reference ? @view_revisions[reference] : @view_sequence}
    end

    # Presentation only, consumed on this revision's UI refresh. Mutations and
    # explicit Refresh always read the server again through ServerWorkspace.
    def view_snapshot(reference)
      presentation_snapshot(reference)&.fetch('overview',nil)
    end

    def take_observed_references
      check!
      @lock.synchronize do
        values=@observed_references.keys
        @observed_references.clear
        values
      end
    end

    private def presentation_snapshot(reference)
      check!
      @lock.synchronize do
        return nil if @last_error || @pending.key?(reference) || @active_job&.first==reference || @retry_job&.first==reference
        @view_values[reference]
      end
    end

    def tick
      return if @closed
      done = @worker.take
      consume_coordination_result(done) if done
      return if @worker.busy?
      # The worker result is consumed once. Keep both the job and its delay
      # until the server clock is available again.
      now=@clock.call
      if @retry_delay
        @retry_at=now+@retry_delay
        @retry_delay=nil
      end
      return if now<@retry_at
      job=@lock.synchronize do
        if @next_deadline && @next_deadline<=now
          @next_deadline=nil
          @deadlines.delete_if do |reference,time|
            if time<=now
              @due[reference]=true
            elsif !@next_deadline || time<@next_deadline
              @next_deadline=time
            end
            time<=now
          end
        end
        if @retry_job
          retry_job=@retry_job
          @retry_job=nil
          retry_job
        elsif @bootstrap
          @bootstrap=false
          [:directory,nil]
        elsif !@due.empty? && (@prefer_timed || @pending.empty?)
          ref=@due.shift.first
          @prefer_timed=false
          [ref,@pending.delete(ref) || {broadcast:false,sender:nil,timed:true}]
        elsif !@pending.empty?
          ref,change=@pending.shift
          @due.delete(ref)
          @prefer_timed=true
          [ref,change]
        end
      end
      return unless job
      started=GameRoomBackground.admit(@worker) do
        check!
        job.first==:directory ? directory : coordinate(job.first,**job.last)
      end
      if started
        @active_job=job
      else
        @lock.synchronize{@retry_job ||= job unless @closed}
      end
    end

    def close
      @lock.synchronize{@closed=true;@pending.clear;@due.clear;@deadlines.clear;@view_revisions.clear;@view_values.clear;@observed_references.clear;@active_job=@retry_job=nil;@bootstrap=false}
      @worker.close
    end

    private def consume_coordination_result(done)
      value, error = done
      remember_presentation(@active_job.first,value) if !error && value && @active_job && @active_job.first!=:directory
      missing=error.is_a?(Publication::Invalid) && error.code==:missing_publication
      if @active_job && @active_job.first!=:directory && ((!error && value) || missing)
        @lock.synchronize do
          @observed_references[@active_job.first]=true
          @observed_references.shift while @observed_references.size>LIMIT
        end
      end
      @last_error=error if error
      cause=error
      cause=cause.cause while cause && cause.cause && !GameRoomNetworkErrors.expected?(cause)
      if cause && (GameRoomNetworkErrors.expected?(cause) || cause.is_a?(IOError) || cause.is_a?(SystemCallError))
        @failures+=1
        @retry_delay=GameRoomNetworkErrors.retry_delay(cause,normal:[30 * 2**[@failures-1,4].min,300].min,rate_limit:60)
        # Startup and one-shot wakes may have no later availability timer.
        # Retain the failed job, not just the delay before unrelated work.
        @lock.synchronize{@retry_job=@active_job unless @closed}
      else
        # A closed window, incomplete roster or invalid fixture belongs to
        # one tournament. Keep the error visible, but do not delay unrelated
        # fixtures as though their connection had failed as well.
        @failures=0
        @retry_at=0
        @last_error=nil unless error
      end
      @active_job=nil
      @lock.synchronize{@bootstrap=true} if error.is_a?(GameRoomNetworkErrors::ClockUnavailable) && @retry_job&.first!=:directory
      if value && value['deadlines']
        @lock.synchronize{value['deadlines'].each{|ref,time|set_deadline(ref,time)}}
      end
    end

    private def remember_presentation(reference,value)
      visible=value.slice('completed','directory','results','blocked','blocked_details','overview')
      return if visible.empty?
      @lock.synchronize do
        return if @view_values[reference]==visible
        @view_values[reference]=Data.freeze_tree(Data.copy(visible,max_bytes:2_097_152,max_nodes:131_072,max_depth:18))
        @view_revisions[reference]=(@view_sequence+=1)
        while @view_values.size>LIMIT
          oldest=@view_values.shift.first
          @view_revisions.delete(oldest)
        end
      end
    end

    # Public for deterministic integration tests; runtime calls it only on the
    # managed worker. A remote wake carries no state or execution permission.
    def coordinate(reference,broadcast:false,sender:nil,timed:false)
      @workspace.read_operation { coordinate_current(reference,broadcast:broadcast,sender:sender,timed:timed) }
    end

    private def coordinate_current(reference,broadcast:,sender:,timed:)
      context=notification_context!(reference,broadcast:broadcast,sender:sender)
      return {} unless context # Only invalidate the invitee's inbox.
      visible={'directory'=>context.slice('publication','members','pairs','pair_requests','invitations')}
      row=context['publication']
      # Only a successfully authenticated observation supersedes the previous
      # timer. Cancelled, started or no-longer-scheduled publications must not
      # retain a stale future wake; failed/unauthorized reads never reach here.
      @lock.synchronize{@deadlines.delete(reference);@due.delete(reference)}
      if !row || !TournamentTiming.started?(row,@clock.call)
        forget_announcements(reference) unless row
        deadline=row && TournamentLifecycle.next_change(row,now:@clock.call)
        schedule(reference,deadline-@clock.call) if deadline
        return visible
      end

      begin
        if context['needs_pair_completion']
          result = @workspace.complete_partnerships_on_worker(publication_ref: reference)
          context = notification_context!(reference, broadcast: !!result, sender: nil)
          visible['directory'] = context.slice('publication','members','pairs','pair_requests','invitations')
        end
        source=@workspace.coordination_view_on_worker(publication_ref:reference)
      rescue Publication::Invalid, PublicService::Error=>error
        raise unless %i[registration_open no_players too_few_players incomplete_pairs unresolved_source_diagnostics].include?(error.code)
        result = visible.merge('blocked'=>error.code.to_s)
        result['blocked_details'] = error.details.transform_keys(&:to_s) if error.respond_to?(:details)
        return result
      end
      visible['results']=source.fetch('results')
      visible['overview']=source.slice('candidate','results','phase_history')
      if source.fetch('results')['completed']
        @lock.synchronize{@deadlines.delete(reference)}
        if reference['author']==@owner && !@finished_references.key?(reference)
          @finished.call(reference)
          @finished_references[reference]=true
        end
        return visible.merge('completed'=>true)
      end
      if reference['author']==@owner
        PhaseDescription.transitions(source).each do |transition|
          key=[reference,transition['phase_id']]
          next if @announced_phases.key?(key)
          @phase_finished.call(reference,transition['phase_id'])
          @announced_phases[key]=true
        end
      end
      if reference['author']==@owner && !@started_references.key?(reference)
        @started.call(reference)
        @started_references[reference]=true
      end
      visible
    end

    private
    def notification_context!(reference,broadcast:,sender:)
      check!
      source=@workspace.notification_context_on_worker(publication_ref:reference)
      people=source.fetch('people')
      eligible=source.fetch('senders')
      raise ProposalNotice::Stale,'Unrelated tournament wake' if sender && !eligible.include?(sender)
      check!
      invited=source.fetch('invitations',[]).select { |entry| entry['status']=='pending' && !entry['resolved'] }
      unless eligible.include?(@owner)
        return nil if sender && !broadcast && invited.any? { |entry| entry['account']==@owner }
        raise ProposalNotice::Stale,'Not a tournament participant'
      end
      source.fetch('partner_changes',[]).each do |change|
        next unless change['author']==@owner
        key=[reference,change['key'],change['index']]
        next if @announced_partners.key?(key)
        @partners_changed.call(reference,change)
        @announced_partners[key]=true
      end
      if broadcast
        names=source['usernames'] || RegistrationProjection.usernames(source.fetch('members'))
        # Pending invitees are not players, but must learn about closed/full
        # registration too. Reuse this event, not a recipient polling loop.
        names=names.merge(invited.to_h { |entry| [entry.fetch('account'),entry.fetch('username')] })
        recipients=(people+invited.map { |entry| entry.fetch('account') }).uniq
        recipients.reject{|person|person==@owner}.each{|person|@wake.call(RegistrationProjection.delivery_name(names,person),reference)}
      end
      source
    end

    def directory
      data=@workspace.directory_on_worker
      now=@clock.call
      memberships=data.fetch('members').each_with_object({}){|person,ids|ids[person['tournament_id']]=true if person['account']==@owner}
      present={}
      refs=data.fetch('announcements').filter_map do |row|
        next unless memberships[row['__id']] || row['__insertion_user'].downcase==@owner
        reference=self.class.reference({'author'=>row['__insertion_user'],'publication_key'=>row['publication_key']})
        present[reference]=true
        start=TournamentTiming.starts_at(row)
        next unless start
        next if !TournamentTiming.optional?(row) && TournamentLifecycle.ending_at(row)<=now
        [reference,[start,now].max]
      end
      # Prune by the authenticated directory, not by an unrelated view-cache
      # capacity. Rotating 65 active tournaments must not replay all notices.
      @started_references.keep_if{|ref,_|present[ref]}
      @finished_references.keep_if{|ref,_|present[ref]}
      @announced_phases.keep_if{|(ref,_),_|present[ref]}
      @announced_partners.keep_if{|(ref,*),_|present[ref]}
      {'deadlines'=>refs}
    end

    def forget_announcements(reference)
      @started_references.delete(reference)
      @finished_references.delete(reference)
      @announced_phases.delete_if{|(ref,_),_|ref==reference}
      @announced_partners.delete_if{|(ref,*),_|ref==reference}
    end

    def schedule(reference,seconds)
      @lock.synchronize{set_deadline(reference,@clock.call+seconds) unless @closed}
    end

    # Called under @lock. Untrusted peer wakes have a separate, bounded
    # queue; no admitted tournament loses its scheduled start to that limit.
    private def set_deadline(reference,time)
      @due.delete(reference)
      @deadlines[reference]=time
      @next_deadline=time if !@next_deadline || time<@next_deadline
    end

    def check!
      raise ServerPlanArchive::ContextChanged,'Account changed' if @closed || Data.account(@user.call).downcase!=@owner
      true
    end
  end
end
