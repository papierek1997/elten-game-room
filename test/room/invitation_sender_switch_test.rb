require_relative '../support/invitation_fresh_endpoint'

module EltenLink
  class Client; end
  module Users
    def self.online(_client); %w[Alice Guest]; end
  end
end
module Session
  class << self; attr_accessor :token; end
end

failures = []
[:picker, :granted, :sent].product([:account, :endpoint, :login]).each do |stage, kind|
  InvitationRepository::SENT_LOCK.synchronize { InvitationRepository::SENT.clear }
  $game_room_test_user = 'Alice'
  Session.token = 'first'
  broker, gateway = NativeLiveSessionsBroker.new, DurableNoticeGateway.new
  app = InvitationAppDriver.new(broker, 'Alice', gateway)
  tr = app.transport
  table = tr.create_room(name: 'Sender scope', game: 'uno', owner: 'Alice', game_options: '{}', private_table: true)
  app.define_singleton_method(:invitation_sending_available?) { true }
  registry = Object.new
  registry.define_singleton_method(:registered) { |names| names }
  app.instance_variable_set(:@game_room_users, registry)
  change = lambda do
    case kind
    when :account then $game_room_test_user = 'Other'
    when :endpoint then tr.instance_variable_get(:@program).live_sessions = broker.endpoint('Alice', fresh: true)
    when :login then Session.token = 'second'
    end
  end
  calls = []
  app.define_singleton_method(:select_invitation_recipient) do |users, _header|
    assert(users == ['Guest'], 'Unexpected candidates')
    change.call if stage == :picker
    users.first
  end
  [[tr, :invite_user, :granted], [app, :send_notification, :sent]].each do |object, method, point|
    original = object.method(method)
    object.define_singleton_method(method) do |*args, **keys|
      calls << point
      value = original.call(*args, **keys)
      change.call if stage == point
      value
    end
  end
  history = app.instance_variable_get(:@table_activity)
  history.define_singleton_method(:append) { |*args, **keys| calls << :history }
  app.send(:show_invite_users, table, source: :online)
  expected = {picker: [], granted: [:granted], sent: [:granted, :sent]}.fetch(stage)
  held = !InvitationRepository::SENT.empty?
  failures << [stage, kind, calls, held] unless calls == expected && held == (stage == :sent)
end
assert(failures.empty?, "Sender changed during invitation: #{failures.inspect}")
puts 'PASS sender scope at recipient picker, private grant and notification delivery'
