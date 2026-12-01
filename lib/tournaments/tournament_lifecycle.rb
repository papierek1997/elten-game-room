require_relative 'publication'
require_relative 'local_registration_time'
module GameRoomTournaments
  module TournamentLifecycle
    module_function
    def full?(settings, registered)
      limit = settings['participant_limit']
      !!(limit && registered >= limit)
    end

    # Derive the visible status and its next local wake-up from the same
    # validated schedule. Nothing is retained between snapshots or renders.
    def status_and_next_change(publication, now:)
      raise Publication::Invalid, :invalid_clock unless Publication::Data.integer?(now)
      return [{state: :completed, archived: false}.freeze, nil] if publication['sporting_completed']==true
      optional=TournamentTiming.optional?(publication)
      unless optional || ['UTC','local_test:system'].include?(publication['timezone'])
        return [{state: :unknown, archived: false}.freeze, nil]
      end
      schedule=TournamentTiming.schedule(publication)
      first=TournamentTiming.starts_at(publication,schedule)
      last=TournamentTiming.deadline_at(publication,schedule)
      opens=publication.fetch('registration_opens_at')
      opens=TournamentTiming.positive(opens) if optional
      closes=TournamentTiming.closes_at(publication,start:first)
      state = if !optional && last && now >= last then :ended
      elsif first && now >= first then :running
      elsif closes && now >= closes then :waiting
      elsif opens && now >= opens then :registration
      else :soon
      end
      status={state: state, archived: false}
      status[:overdue]=!!(last && now>=last) if optional
      wakeup=[publication['expires_at'],opens,closes,first,last].compact.select{|time|time>now}.min
      [status.freeze,wakeup]
    end
    def classify(publication, now:)
      status_and_next_change(publication,now:now).first
    end
    def ending_at(publication)
      return publication['sporting_completed_at'] if publication['sporting_completed']==true && Publication::Data.integer?(publication['sporting_completed_at'])
      return TournamentTiming.deadline_at(publication) if TournamentTiming.optional?(publication)
      converter=publication['timezone']=='UTC' ? :convert_utc : :convert
      windows=StrictJson.parse(publication.fetch('schedule_json'),max_nesting:8).fetch('windows')
      windows.map{|window|LocalRegistrationTime.public_send(converter,window['end_date'],window['end'])}.max
    end
    def next_change(publication,now:)
      status_and_next_change(publication,now:now).last
    end
  end
end
