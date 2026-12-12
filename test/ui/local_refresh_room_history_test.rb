require_relative '../support/background_help_game_screen'

module EltenAPI::Tasks
  class << self
    attr_accessor :during_read
    alias run_without_local_read run
    def run(**options, &block)
      during_read&.call if options[:ui].is_a?(GameRoomUI::PendingOperation) && options[:title] == 'Updating table'
      run_without_local_read(**options, &block)
    end
  end
end

failures = []
[:after, :during].each do |when_select|
  h, screen = screen_fixture(GameRoomGames::Battleship.new)
  vault = HiddenSubmissions::Vault.new(HiddenSubmissions::MemoryStorage.new)
  screen.instance_variable_set(:@hidden_submissions, vault)
  context = GameRoomGames::ActionContext.new(session_id: h.session['__id'], hidden_submissions: vault)
  h.submit('Alice', {'action'=>'begin'}, context: context)
  screen.instance_variable_set(:@activity_repository, TableActivityRepository.new(server_tables: {}, transport: h.transports['Alice']))
  other = TableActivityRepository.new(server_tables: {}, transport: h.transports['Bob'])
  dispatched = picked = false
  select_manual = lambda do
    layout = screen.instance_variable_get(:@layout)
    field = layout.surface.fields.first
    assert(field.is_a?(ListBox), 'Expected the placement menu')
    layout.form.index = layout.form.fields.index(field)
    field.index = 1
    picked = true
    field.trigger(:select)
  end
  EltenAPI::Tasks.during_read = -> { select_manual.call if dispatched && !picked && when_select == :during }
  Form.driver = lambda do |form|
    layout = screen.instance_variable_get(:@layout)
    if !dispatched
      dispatched = true
      h.as('Bob') { other.append(table: h.table, kind: 'chat', message: 'New message') }
    elsif picked
      failures << [when_select, :history] unless layout.history.text.include?('New message')
      board = layout.surface.fields.first
      failures << [when_select, :focus] unless board.is_a?(GridBox) && form.fields[form.index].equal?(board)
      layout.back_button.trigger(:press)
    elsif layout.history.text.include?('New message') && when_select == :after
      select_manual.call
    end
  end
  h.as('Alice') { assert(screen.run == :back && picked, 'Did not exercise room-only refresh') }
  assert(h.events('Alice').size == 1, 'Local placement selection submitted a movement')
end
assert(failures.empty?, "Local setup refresh lost a room update: #{failures.inspect}")
puts 'PASS local board change during and after a room-only update'
