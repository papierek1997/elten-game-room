require_relative '../../support/duck_challenge_native'
require_relative '../../support/krowa_services'
require_relative '../../support/localization'
require_relative '../../../lib/game_screen'

class TowerConfirmationDriver < DuckChallengeNativeDriver
  attr_reader :dialog

  def configure(keys)
    @keys, @dialog = keys.dup, nil
  end

  def tick(form)
    return snapshot([], []) unless form.instance_variable_get(:@wait)
    unless @dialog
      @dialog = form
      choices = form.fields.first
      assert(choices.is_a?(ListBox) && choices.index.zero? && choices.options == %w[Nie Tak],
        'The native surrender confirmation does not default to No')
    end
    key = @keys.shift
    raise 'Unexpected key request in surrender confirmation' unless key && form.equal?(@dialog)

    snapshot(tap(key), [])
  end
end

def verify_surrender_confirmation(mode, players)
  driver = TowerConfirmationDriver.new
  run = KrowaTestGame.new(variant: 'tower', tower_mode: mode, players: players)
  run.automatic
  replay = run.replay
  surface = GameSurfaces.build(run.game.surface_spec(replay, 'Alice'))
  form = GameRoomUI::Form.new(surface.fields, quiet: true)
  surrender = surface.fields.find { |field| field.is_a?(Button) }
  assert(surrender&.label, 'The surrender control is missing')
  screen = GameScreen.allocate
  {game: run.game, session: run.session, repository: run.repository, session_runner: Object.new}.each do |key, value|
    screen.instance_variable_set("@#{key}", value)
  end
  screen.define_singleton_method(:submit_runner_action) { |_, selection, actor, **| run.action(actor, selection) == :ok ? [run.events.last] : nil }
  surface.on_action { |action| screen.instance_variable_set(:@selected_surface_action, action) }

  [[13], [27], [39, 13]].each do |keys|
    form.index = form.fields.index(surrender)
    form.focus
    driver.frame(form, driver.tap(13))
    selected = screen.instance_variable_get(:@selected_surface_action)
    assert(selected&.[]('round') == 1, 'Native surrender lost the displayed round')
    count = run.events.length
    driver.configure(keys)
    SpeechOutput.reset
    confirmed = keys.length == 2
    assert(screen.send(:submit_action, replay) == confirmed, 'Native surrender chose the wrong answer')
    assert(run.events.length == count + (confirmed ? 1 : 0), 'Surrender wrote an event without a Yes')
    assert(SpeechOutput.calls.count { |call| call.first.include?('Czy poddać Wieżę Słów i zakończyć grę?') } == 1,
      'Surrender confirmation was missing or repeated')
    assert(form.index == form.fields.index(surrender) && !driver.dialog.instance_variable_get(:@wait),
      'The dialog did not return to the surrender control')
  end
  assert(run.events.last['action'] == 'krowa_surrender', 'Yes did not surrender')
end

def verify_definition_order(mode, players, missing: false)
  run = KrowaTestGame.new(variant: 'tower', tower_mode: mode, players: players, program: KrowaAudioProgram.new)
  run.automatic
  client = run.game.build_client(run.program)
  client.define_singleton_method(:definition_dialog) { |_| raise 'A solved word opened a definition window' }
  requested, resume_lookup = Queue.new, Queue.new
  definitions = Object.new
  definition = 'Zwierzę domowe z rodziny kotowatych.'
  definitions.define_singleton_method(:definition_for) do |word|
    requested << [word, Thread.current]
    resume_lookup.pop
    raise GameRoomKrowa::DefinitionNotFoundError if missing

    definition
  end
  client.instance_variable_set(:@definitions, definitions)
  screen = GameScreen.allocate
  screen.instance_variable_set(:@game, run.game)
  screen.instance_variable_set(:@repository, run.repository)
  screen.instance_variable_set(:@program, run.program)
  screen.instance_variable_set(:@game_client, client)
  presenter = screen.send(:event_presenter)
  presenter.process_new_events(run.replay, session: run.session)
  SpeechOutput.reset
  run.guess('Alice', 'kot')
  4.times { run.automatic }
  assert(run.replay.state[:phase] == :active && run.replay.state[:round] == 2, 'The authoritative game did not advance')
  old_surrender = {'kind' => 'command', 'action' => 'surrender', 'round' => 1}
  assert(run.game.action_for(old_surrender, run.replay, 'Alice', context: run.context).first == :stale,
    'A confirmation from the previous round surrendered the new round')
  presenter.process_new_events(run.replay, session: run.session)
  word, worker = Timeout.timeout(3) { requested.pop }
  assert(word == 'kot' && worker != Thread.current, 'The public solution was not fetched on a worker')
  assert(presenter.event_presentation_busy? && SpeechOutput.queue.none? { |text| text.match?(/Round 2\./) },
    'The next round was announced before SJP finished')
  resume_lookup << true
  Timeout.timeout(3) do
    while presenter.event_presentation_busy?
      presenter.event_presentation.advance
      Thread.pass
    end
  end
  meaning = missing ? 'No definition in SJP.' : definition
  sequence = SpeechOutput.queue.drop_while { |text| text != 'Solution: kot.' }.take(3)
  next_round = "Round 2. #{run.replay.state[:length]} letters."
  assert(sequence == ['Solution: kot.', meaning, next_round],
    "Wrong order of spoken solution, definition and round: #{SpeechOutput.queue.inspect}")
  assert(SpeechOutput.calls.all? { |_, method, interrupt| method.zero? && interrupt == false },
    'A Tower announcement used interrupting speech')
  before = SpeechOutput.calls.dup
  presenter.process_new_events(run.replay, session: run.session)
  assert(SpeechOutput.calls == before && requested.empty?, 'Refreshing again repeated the definition')
ensure
  resume_lookup << true if resume_lookup
  presenter&.event_presentation&.close
  client&.close
end

GameRoomTestLocalization.use_language('pl')
Session.name = 'Alice'
verify_surrender_confirmation('solo', ['Alice'])
verify_surrender_confirmation('team', %w[Alice Bob])
GameRoomTestLocalization.use_language('en')
verify_definition_order('solo', ['Alice'])
verify_definition_order('team', %w[Alice Bob], missing: true)
puts 'PASS Tower native surrender confirmation and non-interrupting solution, definition and next-round speech'
