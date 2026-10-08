require_relative '../support/background_help_native'
require File.join(EltenTestHost.root, 'src/ui/controls/grid_box')
GridBox = EltenAPI::Controls::GridBox unless defined?(GridBox)
require_relative '../../lib/game_surfaces'
require_relative '../../lib/game_layout'
require_relative '../../games/four_in_a_row'

$native_tutorial_driver = BackgroundHelpNativeDriver.new
EltenAPI::KeyboardState.reset

class GridRefreshRepository
  def players_for(_session); %w[Alice Bob]; end
  def actor_of(event, _session = nil); event.fetch('actor'); end
  def event_id(event); event.fetch('id'); end
end

def assert_silent_grid_refresh(views, message)
  layout = GameRoomLayout::Screen.new(view_spec: views.first, focus_location: [:game, 0],
    chat_text: 'Unchanged draft')
  form = layout.form
  form.focus
  views.drop(1).each do |view|
    $native_tutorial_driver.tick(form)
    form.update
    form.resume_for_refresh
    assert($activecontrols.include?(form), 'Native form is not active during refresh')
    previous = form.fields[form.index]
    blurred = 0
    previous.on(:blur) { blurred += 1 }
    SpeechOutput.reset
    speak(message)
    queue, calls = SpeechOutput.queue.dup, SpeechOutput.calls.dup
    layout.update(view_spec: view, history_items: [message], user_items: %w[Alice Bob], users_header: 'Players')
    assert(!form.fields[form.index].equal?(previous), 'Grid fixture did not replace its control')
    assert(layout.focus_location == [:game, 0], 'Grid refresh changed the focus location')
    assert(SpeechOutput.calls == calls, "Grid refresh produced focus speech: #{SpeechOutput.calls.inspect}")
    assert(SpeechOutput.queue == queue, 'Grid refresh interrupted the queued move announcement')
    assert(blurred.zero?, 'Ordinary grid refresh blurred the focused game field')
    assert(layout.chat.text == 'Unchanged draft', 'Grid refresh changed the chat draft')
    field = form.fields[form.index]
    layout.update(view_spec: view, history_items: [message], user_items: %w[Alice Bob], users_header: 'Players')
    assert(form.fields[form.index].equal?(field), 'Unchanged grid replaced its control')
    assert(SpeechOutput.calls == calls && SpeechOutput.queue == queue, 'Unchanged grid repeated or interrupted speech')
  end
end

views = [%w[empty empty], %w[black empty], %w[black white]].map do |cells|
  GameRoomLayout::ViewSpec.new(surface: GameSurfaces::GridSpec.new(width: 2, height: 1,
    header: 'Board', cells: [cells], row_origin: :bottom))
end
assert_silent_grid_refresh(views, 'Bob dropped a piece in column B')
puts 'PASS native focused GridSpec replacement stays silent and preserves queued speech'

game = GameRoomGames::FourInARow.new
repository = GridRefreshRepository.new
events = %w[Alice Bob].each_with_index.map do |actor, index|
  {'id' => index + 1, 'actor' => actor, 'action' => 'drop', 'value' => (index + 1).to_s}
end
replays = (0..events.length).map { |length| game.replay({}, events.take(length), repository) }
assert(replays.last.accepted_events == events, 'Real Four in a Row fixture did not accept its moves')
views = replays.map { |replay| game.game_view_spec(replay, 'Alice') }
assert_silent_grid_refresh(views, game.describe_event(events.last, repository, replays.last, 'Alice'))
puts 'PASS real Four in a Row replay and native board UI preserve move speech during refresh'
