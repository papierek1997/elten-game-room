require_relative '../../games/contracts'
require_relative '../../lib/game_event_presenter'
require_relative '../support/snapshot_work'

game = Object.new
def game.turn_transition_history_entry(_before, after, event_id:)
  raise unless after.event_id == event_id
  after
end
presenter = GameRoomEventPresenter.new(game: -> { game }, repository: nil, program: nil,
  viewer: nil, client: nil, surface_state: nil, clock: nil, covered: nil, speech: nil,
  trace: nil, session_changed: -> {})
presenter.prepare_presentation_session({'id' => 17})
entry = ->(id, kind, text) { GameRoomGames::HistoryEntry.new(event_id: id, kind: kind, text: text) }
record = ->(id, text) { presenter.remember_turn_transition(nil, entry.call(id, :turn, text), id) }
view = Struct.new(:history)
render = ->(source) { presenter.merge_turn_history!(view.new(source)).history }
log = GameRoomSnapshot::HistoryLog
base = log.from_owned([entry.call(1, :play, 'open'), entry.call(3, :play, 'card'),
  entry.call(3, :detail, 'detail'), entry.call(6, :play, 'six')])
actor_message = +'next'
record.call(3, actor_message)
record.call(5, 'silent')
rendered = render.call(base)
expected = %w[open card detail next silent six]
raise 'a turn should follow all narration for its move' unless rendered.map(&:text) == expected
raise 'a native refresh discarded its owned history' unless rendered.instance_of?(log) && rendered.ordered && rendered.frozen?
actor_message.replace('still mutable')
raise 'refresh retained mutable speaker input' unless rendered.map(&:text) == expected
raise 'same source and displayed history should require no work' unless render.call(base).equal?(rendered) && render.call(rendered).equal?(rendered)

record.call(8, 'after eight')
later = log.append(base, [entry.call(8, :play, 'eight')])
appended = GameRoomTest::SnapshotWork.without_prefix_walk { render.call(later) }
raise 'append changed earlier entries or misplaced the transition' unless appended.first(rendered.size).zip(rendered).all? { |a,b| a.equal?(b) } &&
  appended.map(&:text) == expected + ['eight', 'after eight']
same_id = log.append(later, [entry.call(8, :detail, 'late detail')])
raise 'same-ID late narration belongs BEFORE the turn' unless render.call(same_id).map(&:text).last(3) == ['eight', 'late detail', 'after eight']
record.call(3, 'corrected')
raise 'retroactive turn kept stale speech' unless render.call(same_id).map(&:text)[3] == 'corrected'
replacement = log.from_owned([entry.call(1, :play, 'changed')] + same_id.drop(1))
raise 'same length/last ID masked a rewritten earlier move' unless render.call(replacement).first.text == 'changed'

raw = [entry.call(7, :play, +'old'), entry.call(7, :turn, 'already there')]
raise unless render.call(raw).map(&:text) == %w[corrected silent old] + ['after eight']
raw.first.text.replace('edited')
raise 'cached a mutable input' unless render.call(raw).map(&:text).include?('edited')
unordered = log.from_owned([entry.call(9, :play, 'nine'), entry.call(1, :play, 'one')])
raise 'changed the order of native narration from an unindexed import' unless render.call(unordered).reject { |e| e.kind == :turn }.map(&:text) == %w[nine one]
presenter.prepare_presentation_session({'id' => 4})
raise 'old turns leaked into the next match' unless render.call(base).equal?(base)
puts 'PASS cached turn history preserves narration, ownership, corrections, silent turns and match boundaries'
