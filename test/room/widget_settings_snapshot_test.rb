require_relative '../support/settings_widget'

reader, editor = EltenGameRoom.allocate, EltenGameRoom.allocate
disk = GameRoomPreferences.defaults(EltenGameRoom::GAME_REGISTRY.ids).merge('invitation_notifications' => 'everyone')
reads = discoveries = 0
on_read = nil
[reader, editor].each do |app|
  app.define_singleton_method(:read_json) do |_name, default:|
    reads += 1
    old = Marshal.load(Marshal.dump(disk))
    on_read&.call
    old
  end
  app.define_singleton_method(:update_json) do |_name, default:, &edit|
    next_value = Marshal.load(Marshal.dump(disk))
    edit.call(next_value)
    disk = next_value
  end
end
EltenGameRoom.remember_settings(disk)
writer = EltenGameRoom.volume_settings(editor)
begin
  reader.define_singleton_method(:initialize_services) {}
  transport, lobby = Object.new, Object.new
  transport.define_singleton_method(:start) {}
  lobby.define_singleton_method(:open_table_snapshots) { |**| discoveries += 1; [] }
  reader.instance_variable_set(:@transport, transport)
  reader.instance_variable_set(:@lobby, lobby)
  notice = FakeNotification.new('Bob')
  assert(EltenGameRoom.contact_notification_allowed?(notice), 'Expected invitation before changing settings')
  on_read = lambda do
    on_read = nil
    editor.send(:update_game_room_settings) { |saved| saved['invitation_notifications'] = 'nobody' }
  end
  reader.send(:game_room_settings, reload: true)
  assert(!EltenGameRoom.contact_notification_allowed?(notice), 'Late explicit read overwrote a newer saved privacy setting')
  20.times { reader.send(:load_widget_table_snapshots) }
  assert(reads == 1 && discoveries == 20, 'Widget reread settings or skipped normal discovery')
  assert(disk['invitation_notifications'] == 'nobody' && !EltenGameRoom.contact_notification_allowed?(notice),
    'Controlled invitation and stored preference disagree')
ensure
  writer.close
end
puts 'PASS widget uses shared confirmed settings; late storage reads cannot undo a new save'
