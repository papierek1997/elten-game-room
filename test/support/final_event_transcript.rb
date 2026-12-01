require_relative '../../lib/game_event_presenter'

# Capture the same presenter output a person at the table would receive,
# without needing a sound device. A repeated delivery must stay silent.
module FinalEventTranscript
  def self.read(game, repository, session, before, after, viewer)
    lines = []
    program = Object.new
    program.define_singleton_method(:normalized_settings) { {} }
    presenter = GameRoomEventPresenter.new(game: -> { game }, repository: -> { repository },
      program: -> { program }, viewer: -> { viewer }, client: -> { nil }, surface_state: -> { {} },
      clock: -> { 100.0 }, covered: -> { false }, speech: ->(line) { lines << line },
      trace: ->(*) {}, session_changed: -> {})
    presenter.process_new_events(before, session: session)
    lines.clear
    presenter.process_new_events(after, session: session)
    result = lines.dup
    lines.clear
    presenter.process_new_events(after, session: session)
    raise 'Repeated delivery announced the final event again' unless lines.empty?
    result
  end
end
