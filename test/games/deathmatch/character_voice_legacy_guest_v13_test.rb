require_relative '../../support/deathmatch_session'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'
$game_room_test_user = 'Alice'

module DeathmatchLegacyVoiceGuest
  private

  def receive_message(session, kind, message)
    upstream = GameRoomRealtime::EventChannel.instance_method(:receive_message)
    return upstream.bind_call(self, session, kind, message) unless kind == :unreliable && !host?
    return if @closed || @reconnect_requested || !@session.equal?(session)
    sender = message.sender.user.to_s
    return unless sender.casecmp?(@owner) && authorized?(sender)
    packet = GameRoomRealtime::Protocol.decode(message.data, match: @match, epoch: @epoch)
    action = packet&.dig('d', 'action')
    unless packet && packet['k'] == 'state' && %w[loot arrows combat].include?(action)
      return upstream.bind_call(self, session, kind, message)
    end
    @aux_sequences ||= {}
    @aux_packets ||= {}
    return if packet['n'] <= @aux_sequences.fetch(action, -1)
    @aux_sequences[action] = packet['n']
    @aux_packets[action] = [sender.downcase, packet]
  end
end

(ARGV.empty? ? [0, 1] : ARGV.map { |value| Integer(value) }).each do |professions|
  h = DeathmatchSessionTest::Harness.new(users: %w[Alice Bob Carol],
    options: {'deathmatch_professions' => professions, 'mode' => 'deathmatch', 'frag_limit' => 0})
  begin
    guest = h.clients.fetch('Bob')
    h.channels.fetch('Bob').singleton_class.prepend(DeathmatchLegacyVoiceGuest)
    guest.define_singleton_method(:receive_voice_roster) do |sender, packet|
      receive_snapshot(sender, packet, @clock.call)
    end
    h.programs.fetch('Alice').define_singleton_method(:deathmatch_preferences) do
      {'character_voices' => {'soldier' => 'radio4'}}
    end
    h.programs.fetch('Carol').define_singleton_method(:deathmatch_preferences) do
      {'character_voices' => {'soldier' => 'radio5'}}
    end
    h.clients.each_value { |client| client.send(:refresh_preferences) }
    programs = %w[Bob Carol].to_h do |name|
      program = RadarProgramProbe.new
      audio = GameRoomDeathmatch::Audio.new(program)
      audio.load
      h.clients.fetch(name).instance_variable_set(:@audio, audio)
      [name, program]
    end
    if professions == 1
      h.surfaces.each_value { |surface| surface.on_deathmatch_command.call('profession', 'soldier') }
    end
    received_at = []
    80.times do
      h.advance
      received_at << guest.instance_variable_get(:@snapshot_at)
    end
    updates = received_at.compact.uniq.length
    puts "Legacy guest professions=#{professions}: snapshot_updates=#{updates}, fresh=#{!!guest.send(:fresh_snapshot?, h.now)}, input=#{!!guest.instance_variable_get(:@input_enabled)}"
    assert(updates >= 20, 'Optional voice roster displaced legacy snapshots')
    assert(guest.instance_variable_get(:@voice_roster).nil?, 'Legacy guest consumed an unsupported voice roster')
    assert(h.clients['Alice'].instance_variable_get(:@voice_rows).map(&:last) == %w[radio4 player radio5],
      'Mixed-version roster lost a modern choice or the default voice of the legacy guest')
    engine = h.clients.fetch('Alice').engine
    engine.players.each_with_index do |player, seat|
      player.x, player.y, player.angle, player.shield_left = 4.0, 4.0 + seat * 4, 180.0, 0.0
    end
    start_y = engine.players[1].y
    h.surfaces['Bob'].controls[:forward] = 1
    20.times do
      h.advance
      assert(guest.send(:fresh_snapshot?, h.now) && guest.instance_variable_get(:@input_enabled) && !guest.paused,
        'Legacy guest lost continuous snapshots or enabled input')
    end
    h.surfaces['Bob'].controls[:forward] = 0
    assert(engine.players[1].y < start_y, 'Legacy guest input did not reach host physics')
    reordered_at = []
    30.times do
      h.advance(names: %w[Alice Carol])
      queue = h.native_bus.sessions.fetch('Bob').instance_variable_get(:@queue)
      queue.replace(queue.reverse + queue.select { |kind, _| kind == :unreliable }.reverse)
      guest.frame
      at = guest.instance_variable_get(:@snapshot_at)
      reordered_at << at
      assert(h.now - at <= 0.08 && guest.instance_variable_get(:@input_enabled) && !guest.paused,
        'Delayed or duplicate voice roster displaced a newer legacy snapshot')
    end
    assert(reordered_at.uniq.length >= 10, 'Reordered traffic stopped advancing legacy snapshots')
    engine.players[1].y = 8.0
    engine.players[0].health = 7
    h.surfaces['Bob'].controls[:fire] = true
    h.advance
    h.surfaces['Bob'].controls[:fire] = false
    h.advance(12)
    death = engine.snapshot['fx'].find { |row| row[1] == 'death' && row[2] == 0 }
    assert(death, 'Legacy guest could not kill the modern host through EventChannel')
    {'Bob' => nil, 'Carol' => 'radio4'}.each do |name, voice|
      asset = GameRoomDeathmatch::CharacterVoices.asset('soldier', voice, 'death', death.first)
      assert(programs[name].sounds.any? { |id, _, sound| id == asset && sound.plays > 0 },
        "#{name} did not render #{voice || 'default'} victim voice")
    end
    puts "PASS legacy Channel filter: professions=#{professions}, fresh snapshots, reordered/duplicate rosters, movement, reliable attack, default voice and modern listener choice"
  ensure
    h.close
  end
end

[1, 2].each do |remaining|
  h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob])
  begin
    h.advance(10)
    host = h.clients.fetch('Alice')
    channel = h.channels.fetch('Alice')
    channel.sent.clear
    host.instance_variable_set(:@sequence, GameRoomRealtime::Protocol::MAX_SEQUENCE - remaining)
    # Exercise the optional roster and its superseding snapshot together;
    # unchanged voice metadata otherwise waits for its own heartbeat.
    host.instance_variable_set(:@next_voice_roster, 0.0)
    host.send(:send_state, h.now + 1, GameRoomDeathmatch::Client::NEUTRAL)
    packets = channel.sent.map { |data| JSON.parse(data) }
    if remaining == 1
      assert(packets.empty?, 'Exhausted sequence sent an optional roster without its superseding snapshot')
    else
      assert(packets.map { |packet| packet.dig('d', 'action') } == %w[voices snapshot], 'Last available sequences did not preserve packet order')
      assert(packets.map { |packet| packet['n'] } == [GameRoomRealtime::Protocol::MAX_SEQUENCE - 1, GameRoomRealtime::Protocol::MAX_SEQUENCE],
        'Snapshot did not supersede the optional voice roster at the sequence boundary')
      host.send(:send_state, h.now + 2, GameRoomDeathmatch::Client::NEUTRAL)
      assert(channel.sent.length == packets.length, 'Exhausted sequence emitted an additional packet')
    end
    assert(channel.reasons == ['DeathmatchSequenceExhausted'], 'Sequence exhaustion did not use normal reconnect protection')
  ensure
    h.close
  end
end
puts 'PASS voice/snapshot ordering and reserved sequence capacity at the protocol limit'
