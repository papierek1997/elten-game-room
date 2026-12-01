require_relative '../support/tournament_individual_ui'
require_relative '../support/tournament_window_fields'
require_relative '../../lib/tournaments/tournament_setup_editor'
include GameRoomTest::Assertions
I = TournamentIndividualUI
T = GameRoomTournaments
GameRoomLocalization.boot(settings:{'interface_language'=>'en', 'known_languages'=>['en']})
fixture = I.fixture
saved = []
begin
  [false, true].each do |publish|
    driver = TournamentNativeDriver.new
    driver.step('Game', [13]) { |form| form.fields.first.index = GameRoomGames::CATALOG.ids.index('taboo') }
    driver.step('Tournament name', [publish ? 13 : 27]) do |form|
      seats = I::F.field(form, 'Players per match')
      assert_equal(['4'], seats.options, 'Native public setup offered an unplayable team size')
      I::F.field(form, 'Tournament name').set_text('Public Taboo pairs')
      form.index = form.fields.index(form.accept_button) if publish
    end
    T::TournamentSetupEditor.new(program:fixture[:program], registry:GameRoomGames::CATALOG,
      configure:->(_game, options){ options }, alert:->(message){ raise message },
      clock:-> { Time.local(2026,11,11,15).to_i },
      publish:->(**values){ saved << values; {'status'=>'confirmed'} }).wait
    driver.finish
    assert_equal(publish ? 1 : 0, saved.size, 'Cancellation unexpectedly requested publication')
  end
  assert_equal(4, saved.first[:draft]['players_per_match'])
  alerts, choices = [], %w[tower race]
  driver = TournamentNativeDriver.new
  driver.step('Game',[13]) { |form| form.fields.first.index = GameRoomGames::CATALOG.ids.index('krowa') }
  driver.step('Game') { assert_equal(1, alerts.length, 'Refusal should leave the organizer on the game list') }
  driver.step('Game',[13])
  driver.step('Tournament name',[27]) do |form|
    assert(!I::F.field(form,'Players per match').options.empty?,'Race has no competitive seat count')
    assert_equal(['Choose a mode in which at least two players compete and every player can win.'],alerts)
  end
  T::TournamentSetupEditor.new(program:fixture[:program],registry:GameRoomGames::CATALOG,
    configure:->(_game,options){options.merge('variant'=>choices.shift)},alert:->(message){alerts << message},
    publish:->(**){raise 'Cancelled setup tried to publish'}).wait
  driver.finish
  assert(choices.empty?,'Cooperative mode either escaped the chooser or stranded the organizer')
ensure
  fixture[:program].finalize
  fixture[:program].class.app_runtime.close
end
puts 'PASS native public setup: supported Taboo pairs; Krowa explains cooperative mode and lets the organizer choose a race'
