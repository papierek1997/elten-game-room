require_relative '../support/tournament_individual_ui'
require_relative '../support/tournament_window_fields'
require File.join(EltenTestHost.root,'src/ui/controls/static')
Object.const_set(:Static,EltenAPI::Controls.const_get(:Static)) unless Object.const_defined?(:Static)
require_relative '../../lib/tournaments/tournament_dates_editor'
include GameRoomTest::Assertions
T=GameRoomTournaments
%w[en pl cs es ru].each do |language|
  fixture=TournamentIndividualUI.fixture
  GameRoomLocalization.boot(settings:{'interface_language'=>language,'known_languages'=>[language]})
  l=->(s){GameRoomContent.utf8(GameRoomLocalization.translate(s))}
  alerts=[]
  values=T::TournamentDatesEditor.values(nil)
  editor=T::TournamentDatesEditor.new(program:fixture[:program],values:values,alert:->(s){alerts<<s},clock:-> {Time.utc(2026,10,14,12).to_i})
  driver=TournamentNativeDriver.new
  driver.step(l.call('Dates and playing hours'),[13]) do |form|
    dates=[editor.instance_variable_get(:@open_date), *editor.instance_variable_get(:@dates).values]
    assert_equal([0,0,0,0],dates.map{|date|date.fields.first.options.size},'Hidden optional dates should not build their year lists')
    check=editor.instance_variable_get(:@scheduled).fetch('starts')
    check.checked=true;check.trigger(:change)
    assert_equal([0,0,9999,0],dates.map{|date|date.fields.first.options.size},'Scheduling one date built unrelated lists')
    year=dates[2].fields.first
    year.index=2040;year.trigger(:move)
    check.checked=false;check.trigger(:change);check.checked=true;check.trigger(:change)
    assert_equal(2040,year.index,'Hiding a date lost the chosen year')
    assert(dates[2].date.start_with?('2041-'),'Moving in the year list no longer updates the date')
    check.checked=false;check.trigger(:change)
    editor.instance_variable_get(:@opening).index=2
    editor.send(:update_visibility)
    form.index=form.fields.index(form.accept_button)
  end
  result=editor.run
  driver.finish
  assert_equal({'opens'=>0,'closes'=>0,'starts'=>0,'deadline'=>0,'windows'=>[]},result)
  assert_equal(values,T::TournamentDatesEditor.values(nil),'Editor changed input values')
  now=Time.local(2026,12,1,12).to_i
  [false,true].each do |manual_end|
    stored=manual_end ? values.merge('deadline'=>Time.local(2026,12,26,10).to_i) : values
    editor=T::TournamentDatesEditor.new(program:fixture[:program],values:stored,alert:->(s){raise s},clock:->{now})
    driver=TournamentNativeDriver.new
    driver.step(l.call('Dates and playing hours'),[13]) do |form|
      checks=editor.instance_variable_get(:@scheduled)
      dates=editor.instance_variable_get(:@dates)
      checks['starts'].checked=true;checks['starts'].trigger(:change)
      field=dates['starts'].fields.first
      2.times{field.trigger(:key_right)}
      field.index=19;field.trigger(:move)
      checks['deadline'].checked=true;checks['deadline'].trigger(:change)
      assert_equal(manual_end ? '2026-12-26' : '2026-12-21',dates['deadline'].date)
      unless manual_end
        deadline=dates['deadline'].fields.first
        2.times{deadline.trigger(:key_right)}
        deadline.index=22;deadline.trigger(:move)
        checks['deadline'].checked=false;checks['deadline'].trigger(:change)
        field.index=20;field.trigger(:move)
        checks['deadline'].checked=true;checks['deadline'].trigger(:change)
        assert_equal('2026-12-23',dates['deadline'].date,'Explicit deadline was replaced by a suggestion')
      end
      form.index=form.fields.index(form.accept_button)
    end
    result=editor.run;driver.finish
    assert_equal(manual_end ? 26 : 23,Time.at(result.fetch('deadline')).getlocal.day)
  end
  editor=T::TournamentDatesEditor.new(program:fixture[:program],values:values,alert:->(s){alerts<<s},clock:-> {Time.utc(2026,10,14,12).to_i})
  driver=TournamentNativeDriver.new
  driver.step(l.call('Dates and playing hours'),[27]) do |form|
    editor.instance_variable_get(:@limited).checked=true
    editor.instance_variable_get(:@daily_end).instance_variable_set(:@values,[2000,1,1,18,0])
    editor.send(:save_dates)
    assert_equal(l.call('Choose different start and end times, or turn off the playing-hours limit.'),alerts.last)
    assert(!editor.instance_variable_get(:@finished),'Invalid hours closed the form')
  end
  assert_equal(nil,editor.run)
  driver.finish
  fixture[:program].finalize
  fixture[:program].class.app_runtime.close
end
puts 'PASS native dates in five languages: independent manual controls, empty-window validation, cancel and clean resources'
