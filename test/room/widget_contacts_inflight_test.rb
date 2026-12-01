require_relative '../support/settings_widget'

# Let R fall at either side of the table response, without network sleeps.
[:ttl, :ttl_error, :tables_first, :contacts_first].each do |order|
  now, names, error, lookups = 0.0, ['Bob'], nil, 0
  contacts, tables = WidgetManualWorker.new, WidgetManualWorker.new
  cache = GameRoomContacts::Cache.new(user: 'Alice', clock: -> { now }, worker: contacts,
    loader: -> { lookups += 1; raise error if error; names })
  EltenGameRoom.instance_variable_set(:@contacts_cache, cache)
  ids = %w[Bob Eve].map.with_index { |owner, i| WidgetSnapshot.new(members: [], table: {'__id'=>i+1, 'game'=>'uno', 'owner'=>owner}) }
  program, transport, lobby = EltenGameRoom.allocate, Object.new, Object.new
  transport.define_singleton_method(:start) {}
  lobby.define_singleton_method(:owner_of) { |row| row.fetch('owner') }
  paused = false
  lobby.define_singleton_method(:open_table_snapshots) { |hide_inactive:| Fiber.yield(:listing) if paused; ids }
  program.instance_variable_set(:@transport, transport)
  program.instance_variable_set(:@lobby, lobby)
  program.define_singleton_method(:initialize_services) {}
  program.define_singleton_method(:game_room_settings) { {'widget_games'=>['uno'],'widget_contacts_only'=>true,'widget_show_unavailable'=>true} }
  spoken = []
  widget = GameRoomWidget::TableList.new(loader: -> { program.send(:load_widget_table_snapshots) }, worker: tables,
    labeler: ->(r) { r.table['owner'] }, id_for: ->(r) { r.table['__id'] }, opener: ->(*) {},
    clock: -> { now }, manual_refresh: -> { cache.snapshot(force: true) })
  widget.define_singleton_method(:sayoption) { spoken << options[index] }
  begin
    widget.focus
    contacts.finish
    now = 5
    widget.update; tables.finish; widget.update
    assert(spoken == ['Bob'], "#{order}: missing initial result")
    spoken.clear
    names = ['Eve']
    if [:ttl, :ttl_error].include?(order)
      now = 65
      widget.focus
      assert(widget.options == ['Bob'] && contacts.busy?, 'Automatic refresh must preserve the previous list')
      widget.refresh(announce: true)
      tables.finish
      widget.update
      assert(widget.options.empty? && widget.empty_label == 'Loading contacts' && spoken.empty?, "#{order}: R acknowledged stale contacts")
      error = IOError.new('offline') if order == :ttl_error
      contacts.finish
    else
      now = 10
      paused = true
      widget.update
      held = Fiber.new { tables.finish }
      assert(held.resume == :listing, 'Did not reach pending discovery')
      widget.refresh(announce: true)
      contacts.finish if order == :contacts_first
      paused = false
      held.resume; widget.update
      assert(!spoken.include?('Bob'), "#{order}: R acknowledged a result calculated before R")
      contacts.finish if order == :tables_first
    end
    3.times { now += 5; widget.update; tables.finish if tables.busy?; widget.update }
    expected = order == :ttl_error ? 'Bob' : 'Eve'
    assert(lookups == 2 && widget.options == [expected] && spoken == [expected], "#{order}: expected two contact requests and one fresh announcement, got #{[lookups, widget.options, spoken]}")
  ensure
    widget.close
    EltenGameRoom.contacts_stop
  end
end
puts 'PASS explicit widget refresh joins pending contacts and presents current filtered table rows once'
