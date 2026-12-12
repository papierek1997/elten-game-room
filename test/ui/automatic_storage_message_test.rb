require_relative '../support/game_session_runner_deadline'
require_relative '../support/hidden_submission_files'
require_relative '../../lib/game_screen'

def check_draft(dir, deliver_before_retry:)
  h = NativeRoomHarness.new(game: GameRoomGames::Categories.new, users: %w[Alice Bob])
  h.start
  owner, guest = h.users.map { |user| runner_for(h, user) }
  begin
    initial = h.replay('Bob')
    step(h, owner, count: 3)
    current = h.replay('Bob')
    clock = RunnerTestClock.new(current.state.fetch(:deadline))
    guest.instance_variable_set(:@clock, clock)
    program = HiddenSubmissionFiles.new(dir)
    path = HiddenSubmissions::ProgramStorage::DEFAULT_PATH
    program.blocked = [path, path + '.recovery.json']
    guest.instance_variable_get(:@context_template).hidden_submissions = HiddenSubmissions::Vault.new(program.storage)
    sheet = GameRoomSessionRunner::CapturedSurface.new({'kind'=>'answer_sheet', 'action'=>'submit',
      'answers'=>{'country'=>'private answer'}})
    screen = GameScreen.allocate
    {session_runner: guest, game: h.game, session: h.session}.each { |k, v| screen.instance_variable_set(:"@#{k}", v) }
    messages = []
    screen.define_singleton_method(:alert) { |text| messages << text }
    screen.send(:publish_session_view, current, sheet)
    step(h, guest, 'Bob', count: 5)
    assert(h.replay('Bob').state[:commitments].empty?, 'Unstored answers were sent')
    assert(guest.instance_variable_get(:@automatic_retry_key), 'The guest did not try to submit at the deadline')
    screen.send(:publish_session_view, initial, nil)
    assert(messages.empty?, 'Stale frame announced an error from a different round')
    expected = []
    if deliver_before_retry
      expected << 'Your answers could not be saved on this device. They were not sent.'
      2.times { screen.send(:publish_session_view, current, sheet) }
      assert(messages == expected, 'No single storage warning reached the current sheet')
    else
      # Restore the UI-owned draft without consuming the pending error.
      screen.send(:publish_runner_view, guest, h.session, current, busy: false, surface: sheet)
    end
    program.blocked = []
    program.retry_now
    guest.instance_variable_set(:@automatic_retry_at, 0)
    step(h, guest, 'Bob')
    assert(h.replay('Bob').state[:commitments].key?('Bob'), 'Retry did not commit the recovered sheet')
    screen.send(:publish_session_view, current, sheet)
    assert(messages == expected, 'Successful retry left a late failure notice')
  ensure
    guest.close
    owner.close
  end
end
[true, false].each do |deliver|
  Dir.mktmpdir('categories-draft-') { |dir| check_draft(dir, deliver_before_retry: deliver) }
end
puts 'PASS deadline storage error reaches the current foreground sheet once without a game client'
