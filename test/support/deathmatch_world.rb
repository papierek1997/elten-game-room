require_relative 'background_help_native'
require_relative 'deathmatch_client'
require_relative 'deathmatch_audio'
require_relative '../../lib/deathmatch/audio'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../lib/game_surfaces/deathmatch_surface'

module DeathmatchWorldTest
  class Program < DeathmatchClientTest::NativeProgram
    attr_reader :probe
    def initialize(bus, name)
      super
      @probe = RadarProgramProbe.new
    end
    def create_sound_from_asset(asset, loop:)
      raise "Unregistered audio asset: #{asset}" unless GameRoomDeathmatch::Audio::ASSETS.include?(asset)
      @probe.create_sound_from_asset(asset, loop: loop)
    end
    def manage(sound); @probe.manage(sound); end
    def release(resource)
      resource.is_a?(RadarSoundProbe) ? @probe.release(resource) : super
    end
  end

  class Harness < DeathmatchClientTest::Harness
    def initialize(map: 'rtr_arena', players: %w[Alice Bob])
      super(native: true, players: players, viewers: %w[Alice Bob], options: {'map' => map})
    end
    def add(name, connected: true)
      @members << name unless @members.include?(name)
      @programs[name] = Program.new(@native_bus, name)
      @audios[name] = GameRoomDeathmatch::Audio.new(@programs[name], clock: -> { @now })
      @surfaces[name], @forms[name] = DeathmatchClientTest::Surface.new, DeathmatchClientTest::Form.new
      client = GameRoomDeathmatch::Client.new(@programs[name], GameRoomGames::Deathmatch.new, clock: -> { @now }, audio: @audios[name],
        channel_factory: ->(**args) { @channels[name] = GameRoomDeathmatch::Channel.new(**args,
          work_factory: -> { @native_bus.work }, event_work_factory: -> { @native_bus.work }) })
      client.bind_screen(session_id: 300, table_id: 20, owner: @owner, viewer: name, members: -> { @members })
      client.start
      client.before_wait(@replay, name)
      client.attach_view(@forms[name], @surfaces[name])
      @clients[name] = client
    end
    def connect
      advance(100)
      assert(@clients.values.none?(&:paused), 'Native world fixture never became ready')
      assert(@channels.values.all? { |c| c.instance_of?(GameRoomDeathmatch::Channel) }, 'Fixture bypassed production Channel')
      assert(@clients['Alice'].engine.instance_of?(GameRoomDeathmatch::Engine), 'Fixture replaced the actual Engine')
      self
    end
    def engine; @clients.fetch('Alice').engine; end
    def guest; @clients.fetch('Bob'); end
    def input(name = 'Bob', **values); @surfaces.fetch(name).controls.merge!(values); end
    def command(value, name = 'Bob')
      input(name, commands: [value])
      advance(5, seconds: 0.02)
    end
    def setup_combat
      engine.players.each { |p| p.shield_left = 0; p.health = 5000 }
      engine.players[0].x, engine.players[0].y = 4.0, 7.0
      engine.players[1].x, engine.players[1].y, engine.players[1].angle = 4.0, 4.0, 0.0
      advance(4)
    end
    def prize(kind, id = 1, seat: 1)
      player = engine.players.fetch(seat)
      item = engine.presents.slots.fetch(0)
      item.x, item.y, item.kind, item.weapon_id, item.active = player.x.round, player.y.round, kind, id, true
      advance(3)
    end
    def select(id)
      13.times do
        return if engine.weapon(1).id == id
        command('weapon_next')
      end
      raise "Weapon #{id} not acquired"
    end
    def sounds(name = 'Bob', asset: nil)
      @programs.fetch(name).probe.sounds.select { |a, _loop, _s| !asset || a == asset }
    end
    def plays(asset, name = 'Bob'); sounds(name, asset: asset).sum { |_a, _l, sound| sound.plays }; end
    def packets(name = 'Alice', reliable: false)
      session = @native_bus.sessions.fetch(name)
      (reliable ? session.reliable_sent : session.sent).to_a.map { |data, _to| JSON.parse(data) }
    end
    def deliver(body, sequence:, sender: 'Alice', target: 'Bob', kind: 'state', epoch: nil, match: nil)
      channel = @channels.fetch(target)
      wire = GameRoomRealtime::Protocol.encode(match: match || @clients.fetch(target).instance_variable_get(:@match), epoch: epoch || channel.epoch,
        sequence: sequence, kind: kind, body: body)
      session = @native_bus.sessions.fetch(target)
      kind == 'event' ? session.deliver_event(sender, wire) : session.deliver(sender, wire)
      wire
    end
    def assert_packet_bound
      sizes = @native_bus.sessions.values.flat_map { |s| (s.sent + s.reliable_sent.to_a).map { |data, _to| data.bytesize } }
      assert(!sizes.empty? && sizes.max <= 1100, "Native packet exceeded 1100 bytes: #{sizes.max}")
      assert(@native_bus.sessions['Alice'].reliable_sent.to_a.empty?, 'World snapshots entered reliable FIFO')
      sizes.max
    end
    def native_guest
      driver = DeathmatchClientTest::KeyboardDriver.new(self)
      $native_tutorial_driver = driver
      EltenAPI::KeyboardState.reset
      spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: @replay.players,
        viewer: 1, scores: @replay.state[:scores], deaths: @replay.state[:deaths], finished: false, can_join: false)
      surface = GameSurfaces::DeathmatchSurface.new(spec)
      surface.fields.first.instance_variable_set(:@clock, -> { @now })
      form = GameRoomUI::Form.new(surface.fields, quiet: true)
      form.focus
      guest.attach_view(form, surface)
      @surfaces['Bob'], @forms['Bob'] = surface, form
      NativeInput.new(self, driver, form)
    end
  end

  class NativeInput
    def initialize(harness, driver, form); @h, @driver, @form = harness, driver, form; end
    def frame(events = [], held: [])
      @driver.frame(@form, events, held: held)
      @h.native_bus.finish
      @h.clients.fetch('Alice').frame
    end
    def wait(count, held: []); count.times { frame(held: held) }; end
    def tap(key); frame([[key, true, @driver.state([key])], [key, false]]); end
    def press(key); frame([[key, true, @driver.state([key])]], held: [key]); end
    def release(key); frame([[key, false]]); end
  end
end
