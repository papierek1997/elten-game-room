require 'json'
require 'digest'

module DeathmatchEffectDelivery
  module Recording
    attr_reader :recorded_effects

    private

    def effect(kind, seat, target = nil, x: nil, y: nil)
      super
      player = players[seat]
      (@recorded_effects ||= []) << [@effect_sequence, kind, seat,
        (x || player.x).round(3), (y || player.y).round(3), target]
    end
  end

  def self.run(engine_class, weapons:, seconds: 60)
    engine = Class.new(engine_class) { prepend Recording }.new(player_count: 8, seed: 47)
    engine.players.each_with_index do |player, seat|
      player.x, player.y, player.angle = 2.0 + seat * 3, 2.0, 180.0
      player.shield_left = 0.0
      weapons.uniq.each do |id|
        100.times { engine.inventories[seat].pickup(id) }
      end
      engine.command(seat, "weapon_select_#{weapons[seat]}")
    end
    client = GameRoomDeathmatch::Client.allocate
    client.instance_variable_set(:@match, 'd' * 32)
    client.instance_variable_set(:@epoch, 'e' * 32)
    snapshots, packets = {}, {}
    snapshot_trace, wire_trace = Digest::SHA256.new, Digest::SHA256.new
    max_bytes, max_effects, max_ricochets = 0, 0, 0
    inputs = (0...8).to_h { |seat| [seat, {fire: true}] }
    (seconds * 100).times do |frame|
      engine.players.each_with_index do |player, seat|
        engine.command(seat, 'reload') if player.ammo <= 0 && player.reload_left.zero?
        if frame > 0 && (frame % 1000).zero?
          engine.command(seat, "weapon_select_#{weapons[(seat + frame / 1000) % 8]}")
        end
      end
      engine.step(0.01, inputs: inputs)
      next unless (frame % 5) == 4
      state = engine.snapshot
      effects = state.fetch('fx')
      effects.each { |row| snapshots[[row[0], row[1]]] = row }
      primary = effects.reject { |row| row[1] == 'ricochet' }
      snapshot_trace.update(JSON.generate(state.merge('fx' => primary)))
      body = {'action' => 'snapshot', 'g' => 1, 'r' => 'r' * 64, 'paused' => false, 'state' => state}
      packet = client.send(:encode_packet, body, kind: 'state', sequence: frame / 5 + 1)
      max_bytes = [max_bytes, packet.bytesize].max
      max_effects = [max_effects, primary.length].max
      max_ricochets = [max_ricochets, effects.length - primary.length].max
      raise 'Packet exceeds unchanged protocol limit' if packet.bytesize > GameRoomRealtime::Protocol::MAX_BYTES
      decoded = JSON.parse(packet)
      wire_effects = decoded.fetch('d').fetch('state').fetch('fx')
      wire_effects.each { |row| packets[[row[0], row[1]]] = row }
      decoded['d']['state']['fx'] = wire_effects.reject { |row| row[1] == 'ricochet' }
      wire_trace.update(JSON.generate(decoded))
      raise 'Packet encoding mutated the engine snapshot' unless state == engine.snapshot
    end
    tally = ->(rows) { rows.map { |row| row[1] }.tally }
    {'generated' => tally.call(engine.recorded_effects), 'snapshot' => tally.call(snapshots.values),
      'wire' => tally.call(packets.values), 'snapshot_trace' => snapshot_trace.hexdigest,
      'wire_trace' => wire_trace.hexdigest, 'max_bytes' => max_bytes,
      'max_primary_effects' => max_effects, 'max_ricochet_effects' => max_ricochets}
  end
end
