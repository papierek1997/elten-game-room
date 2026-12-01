# frozen_string_literal: true
require_relative '../support/tournament_native'
require_relative '../support/tournament_public_ui'
require_relative '../support/localization'
require_relative '../../lib/tournaments/public_screen'

GameRoomTestLocalization.use_language('en')
base = TournamentPublicUI.publication(11)
done = base.merge('sporting_completed'=>true, 'sporting_completed_at'=>212)
reference = {'author'=>base.fetch('__insertion_user').downcase, 'publication_key'=>base.fetch('publication_key')}
[[[done], :results], [[TournamentPublicUI.publication(22), done], :results],
 [[base], :overview], [[], :results]].each do |rows, action|
  driver = TournamentNativeDriver.new
  alerts, seen = [], []
  callback = ->(row) { seen << row.fetch('__id') }
  args = TournamentPublicUI.arguments(TournamentPublicUI.snapshot(rows), results: callback, overview: callback,
    reference: reference, initial_action: action, alert: ->(msg) { alerts << msg })
  GameRoomTournaments::PublicScreen.new(**args.except(:publication,:snapshot), clock: -> { 201 }).run
  assert_equal(rows.empty? ? [] : [11], seen)
  assert_equal(rows.empty? ? ['This tournament is no longer available.'] : [], alerts)
  assert(SpeechOutput.calls.empty? && NVDA.calls.empty?, 'The invisible tournament directory reached speech or Braille')
  driver.finish
end
puts 'PASS direct tournament results/overview and missing notice do not focus an unrelated directory'
