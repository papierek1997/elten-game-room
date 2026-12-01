# encoding: UTF-8
require_relative 'ui_dialogs'
require_relative 'tournament_datetime_field'
require_relative 'tournament_timing'
require_relative 'playing_days'

module GameRoomTournaments
  class TournamentDatesEditor < Dialogs::Window
    using GameRoomLocalization::Translations

    def self.values(publication)
      return {'opens'=>nil,'closes'=>0,'starts'=>0,'deadline'=>0,'windows'=>[]} unless publication
      schedule=TournamentTiming.schedule(publication)
      values={'opens'=>publication['registration_opens_at'],'closes'=>publication['registration_closes_at'],
        'starts'=>TournamentTiming.starts_at(publication,schedule) || 0,'deadline'=>TournamentTiming.deadline_at(publication,schedule) || 0,
        'windows'=>Publication::Data.copy(schedule.fetch('windows'))}
      values['timezone']=publication.fetch('timezone') unless values['windows'].empty?
      hours=schedule['daily_hours']
      values['daily_hours']=Publication::Data.copy(hours) if hours
      values
    end

    def self.validation_message(code)
      case code
      when :registration_opens_after_start then _("Registration cannot open after the tournament starts.")
      when :registration_after_start then _("Registration must close no later than the tournament starts.")
      when :invalid_registration_time,:invalid_registration_window then _("Registration cannot close before it opens.")
      when :deadline_before_start then _("The deadline must be later than the tournament start.")
      when :invalid_playing_hours then _("Choose different start and end times, or turn off the playing-hours limit.")
      end
    end

    def initialize(program:,values:,alert:,clock:)
      @program,@alert,@clock=program,alert,clock
      @values=Publication::Data.copy(values)
    end

    private

    def build_form
      now=Time.at(@clock.call).getlocal
      introduction=readonly(_("Dates and playing hours"),_("Dates are optional. Without a date, you open or close registration and start the tournament yourself. The final deadline prevents new matches from starting, but does not stop games already in progress or award results."))
      @opening=ListBox.new([_("Immediately"),_("At a chosen time"),_("Manually by the organizer")].map{|s|text(s)},
        header:text(_("Open registration")),index:@values['opens'].nil? ? 0 : @values['opens']==0 ? 2 : 1,flags:ListBox::Flags::AnyDir,quiet:true)
      @open_date=TournamentDateTimeField.new(time:@values['opens'].to_i>0 ? Time.at(@values['opens']).getlocal : now,label:text(_("Registration opens")),deferred:true)
      @dates={}
      @scheduled={}
      [['closes',_("Schedule the close of registration"),_("Registration closes")],
        ['starts',_("Schedule the tournament start"),_("Tournament starts")],
        ['deadline',_("Set an optional deadline"),_("Tournament deadline")]].each do |key,label,date_label|
        @scheduled[key]=CheckBox.new(text(label),checked:@values[key]>0)
        @dates[key]=TournamentDateTimeField.new(time:@values[key]>0 ? Time.at(@values[key]).getlocal : now+3600,label:text(date_label),deferred:true)
      end
      if @values['deadline'].zero?
        @dates['deadline'].suggest_day_after(@dates['starts'])
        @dates['starts'].on_change { @dates['deadline'].suggest_day_after(@dates['starts']) }
      end
      hours=@values['daily_hours']
      @limited=CheckBox.new(text(_("Limit playing hours")),checked:!hours.nil?)
      if !@values['windows'].empty?
        @keep_windows=CheckBox.new(text(_("Keep existing playing windows")),checked:true)
        intervals=PlayingDays.local_intervals(@values['windows'],timezone:@values.fetch('timezone','UTC'))
        description=intervals.map{|first,last|"#{first.strftime('%Y-%m-%d %H:%M')} – #{last.strftime('%Y-%m-%d %H:%M')}"}.join("\n")
        @windows_description=readonly(_("Playing windows"),
          _("Playing windows are shown in your local time zone; stored times use UTC.")+"\n"+description)
      end
      @daily_start=time_field(hours && hours['start'] || '18:00',_("Daily start time"))
      @daily_end=time_field(hours && hours['end'] || '22:00',_("Daily end time"))
      @offsets=(-720..840).step(15).to_a
      offset=hours ? hours['utc_offset_minutes'] : now.utc_offset/60
      @zone=ListBox.new(@offsets.map{|n|TournamentTiming.offset_label(n)},header:text(_("Time zone (fixed UTC offset)")),
        index:@offsets.index(offset) || @offsets.index(0),flags:ListBox::Flags::AnyDir,quiet:true)
      @hours_help=readonly(_("Playing hours"),_("The same hours apply every day. An end time earlier than the start time means the following day. The selected UTC offset does not change with daylight saving time. Games already started may continue."))
      save=button(_("Use these settings")){save_dates}
      back=button(_("Cancel"))
      fields=[introduction,@opening,*@open_date.fields]
      @dates.each{|key,part|fields.concat([@scheduled[key],*part.fields])}
      @hour_fields=[*@daily_start.fields,*@daily_end.fields,@zone,@hours_help]
      make_form(fields+[@keep_windows,@windows_description,@limited,*@hour_fields,save,back].compact,cancel:back)
      @form.accept_button=save
      @opening.on(:move){interaction(restore:false,focus:false){update_visibility}}
      @scheduled.values.each{|control|control.on(:change){interaction(restore:false,focus:false){update_visibility}}}
      @limited.on(:change){interaction(restore:false,focus:false){@keep_windows.checked=false if @limited.checked && @keep_windows; update_visibility}}
      @keep_windows&.on(:change){interaction(restore:false,focus:false){@limited.checked=false if @keep_windows.checked; update_visibility}}
      update_visibility
    end

    def update_visibility
      show_date(@open_date,@opening.index==1)
      @dates.each{|key,part|show_date(part,@scheduled[key].checked)}
      @hour_fields.each{|field|@limited.checked ? @form.show(field) : @form.hide(field)}
      if @windows_description
        @keep_windows.checked ? @form.show(@windows_description) : @form.hide(@windows_description)
      end
    end

    def show_date(part,visible)
      part.activate if visible
      part.fields.each{|field|visible ? @form.show(field) : @form.hide(field)}
    end

    def time_field(value,label)
      h,m=value.split(':').map(&:to_i)
      TournamentDateTimeField.new(time:Time.utc(2000,1,1,h,m),label:text(label),parts: :time)
    end

    def save_dates
      values=@values.merge('windows'=>(@keep_windows&.checked ? @values['windows'] : []),'opens'=>case @opening.index
        when 0 then nil
        when 1 then LocalRegistrationTime.convert(@open_date.date,@open_date.time)
        else 0
        end)
      @dates.each do |key,part|
        values[key]=@scheduled[key].checked ? LocalRegistrationTime.convert(part.date,part.time) : 0
      end
      values.delete('daily_hours')
      values.delete('timezone') if values['windows'].empty?
      values['daily_hours']={'start'=>@daily_start.time,'end'=>@daily_end.time,'utc_offset_minutes'=>@offsets.fetch(@zone.index)} if @limited.checked
      row={'schema_version'=>2,'registration_opens_at'=>values['opens'] || @clock.call,'registration_closes_at'=>values['closes']}
      schedule={'windows'=>values['windows'],'starts_at'=>values['starts'],'deadline_at'=>values['deadline']}
      schedule['daily_hours']=values['daily_hours'] if values['daily_hours']
      TournamentTiming.validate!(row,schedule)
      finish(values)
    rescue Publication::Invalid=>error
      message=self.class.validation_message(error.code) || _("Check tournament settings and dates: %{reason}")
      @alert.call(text(message)%{reason:error.code})
    rescue LocalRegistrationTime::Invalid=>error
      @alert.call(error.message)
    end
  end
end
