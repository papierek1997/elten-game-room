require_relative 'realtime_event_channel'

require_relative 'host_controls'
require_relative '../../games/deathmatch'
require_relative '../../lib/deathmatch/client' if File.file?(File.expand_path('../../lib/deathmatch/client.rb', __dir__))

module DeathmatchClientTest
  Replay = Struct.new(:players, :state, :finished) do
    def finished?; !!finished; end
  end
  Player = Struct.new(:x, :y, :angle, :health, :ammo, :reload_left, :respawn_left, :shield_left, :kills, :deaths)
  # A narrow deterministic fixture for transport tests, not a replacement physics test.
  class Engine
    attr_reader :players, :steps, :commands, :frame_aim_target
    def initialize(player_count:, scores: nil, deaths: nil, kill_sequence: 0, map: nil, seed: nil)
      @players, @steps, @commands, @kills, @serial = [], [], [], [], kill_sequence
      player_count.times { add_player }
      @players.each_with_index { |p, i| p.kills = scores&.[](i) || 0; p.deaths = deaths&.[](i) || 0 }
    end
    def add_player
      @players << Player.new(2 + @players.length * 2, 2, 0, 100, 12, 0, 0, 0, 0, 0)
    end
    def step(dt, inputs: {}, aim_seat: nil)
      @steps << [dt, inputs]
      inputs.each do |seat, input|
        p = @players[seat]
        p.y += input[:forward].to_f * dt
        p.x += input[:strafe].to_f * dt
        next unless input[:fire] && p.ammo > 0 && @players.length > 1
        p.ammo -= 1
        victim = (seat + 1) % @players.length
        @players[victim].health -= 25
        next unless @players[victim].health <= 0
        @players[victim].health = 100
        @players[victim].deaths += 1
        p.kills += 1
        @serial += 1
        @kills << {id: @serial, killer: seat, victim: victim}
      end
    end
    def command(seat, value, aim_offset: 0.0); @commands << [seat, value]; end
    def drain_kills; result, @kills = @kills, []; result; end
    def snapshot
      {'p' => @players.map { |player| player.to_a + [0.0, 0.0, 0, 2, (1 << 0) | (1 << 4) | (1 << 9)] },
        'fx' => [], 'k' => @serial}
    end
  end
  class Bot
    def initialize(seat); @seat = seat; end
    def input(_engine, _dt); {forward: 0, strafe: 0, turn: 0, fire: false}; end
  end
  class Audio
    attr_reader :updates, :resets, :ticks, :closed
    def initialize; @updates, @resets, @ticks = [], 0, 0; end
    def load; end
    def reset; @resets += 1; end
    def update(snapshot, viewer:, paused:, radar_paused: paused, frame_aim_target: nil); @updates << [Marshal.load(Marshal.dump(snapshot)), viewer, paused]; end
    def tick; @ticks += 1; end
    def silence(preserve_death: false); end
    def close; @closed = true; end
  end
  class Form
    attr_reader :timers
    def initialize; @timers = []; end
    def add_timer(timer); @timers << timer; end
    def delete_timer(timer); @timers.delete(timer); end
  end
  class Surface
    attr_accessor :on_deathmatch_command, :controls, :active
    attr_reader :snapshot, :status, :clears
    def initialize
      @active, @clears = true, 0
      @controls = {forward: 0, strafe: 0, turn: 0, fire: false, commands: []}
    end
    def input(_form)
      value = @controls.dup
      @controls[:commands] = []
      value
    end
    def input_active?(_form); @active; end
    def clear_input
      @clears += 1
      @controls = {forward: 0, strafe: 0, turn: 0, fire: false, commands: []}
    end
    def present(snapshot, status); @snapshot, @status = snapshot, status; end
  end
  class Channel
    attr_accessor :epoch, :connected, :required_members, :drop
    attr_reader :match, :viewer, :owner, :packets, :events, :sent, :event_sent, :reasons, :dialect, :routing
    def initialize(network, **args)
      @network, @match, @viewer, @owner = network, args[:match], args[:viewer], args[:owner]
      @epoch, @connected = 'epoch1', true
      @packets, @events, @sent, @event_sent, @reasons = [], [], [], [], []
      network[@viewer] = self
    end
    def configure_p2p(_options); end
    def enable_events(dialect, routing:); @dialect, @routing = dialect, routing; end
    def connected?; @connected; end
    def required_members_present?; connected?; end
    def tick; end
    def take_packets; result, @packets = @packets, []; result; end
    def take_events; result, @events = @events, []; result; end
    def send(data); deliver(data, false); end
    def send_event(data); deliver(data, true); end
    def deliver(data, event)
      return false unless connected?
      (event ? @event_sent : @sent) << data
      return true if @drop
      @network.each do |name, channel|
        next if name == @viewer || !channel.connected?
        next if @viewer != @owner && name != @owner
        (event ? channel.events : channel.packets) << [@viewer, JSON.parse(data)]
      end
      true
    end
    def reconnect(reason: nil); @reasons << reason; @connected = false; end
    def close; @connected = false; end
  end
  class NativeBus
    attr_reader :endpoints, :sessions, :workers
    def initialize; @endpoints, @sessions, @workers, @generation = {}, {}, [], 0; end
    def endpoint(name)
      @endpoints[name] = NativeEndpoint.new(self, name)
    end
    def create(name, metadata)
      @generation += 1
      @metadata = metadata
      @id = "deathmatch-native-#{@generation}"
      session(name)
    end
    def session(name)
      @sessions[name] = NativeSession.new(self, name, @id)
    end
    def invite(name, sender)
      endpoint = @endpoints[name]
      return unless endpoint && !endpoint.closed?
      endpoint.enqueue(ChannelInvitation.new(session(name), sender: sender, metadata: @metadata))
    end
    def finish
      @workers.dup.each { |worker| worker.finish if worker.operation }
    end
    def work
      value = ChannelWork.new
      @workers << value
      value
    end
  end
  class NativeEndpoint < ChannelEndpoint
    def initialize(bus, name); super(name); @bus, @name = bus, name; end
    def create_session(**options)
      @creates << options
      @created = @bus.create(@name, options[:metadata])
    end
    def close
      super
      @bus.sessions[@name]&.close
    end
  end
  class NativeSession < ChannelSession
    attr_accessor :fail_next, :drop
    def initialize(bus, name, id)
      super(id, name, [name])
      @bus, @name, @self_id = bus, name, name
    end
    def participants
      @bus.sessions.filter_map { |name, session| ChannelParticipant.new(name, name) if session.id == @id && session.state == :open }
    end
    def invite(name); @bus.invite(name, @name); end
    def deliver(user, data); (@queue ||= []) << [:unreliable, ChannelMessage.new(ChannelParticipant.new(user, user), data)]; end
    def deliver_event(user, data); (@queue ||= []) << [:reliable, ChannelMessage.new(ChannelParticipant.new(user, user), data)]; end
    def receive(timeout:); raise 'blocking receive' unless timeout == 0; (@queue ||= []).shift; end
    def send_unreliable(data, to:)
      @sent << [data, to.map(&:user)]
      to.each { |target| @bus.sessions[target.user].deliver(@name, data) } unless @drop
    end
    def send_reliable(data, to:)
      if @fail_next
        @fail_next = false
        raise EltenAPI::Communication::ConnectionError, 'injected reliable RPC failure'
      end
      (@reliable_sent ||= []) << [data, to.map(&:user)]
      to.each { |target| @bus.sessions[target.user].deliver_event(@name, data) } unless @drop
      Struct.new(:results).new(to.to_h { |target| [target, :delivered] })
    end
  end
  class NativeProgram
    def initialize(bus, name); @bus, @name = bus, name; end
    def communication; @bus.endpoint(@name); end
    def release(_endpoint); end
  end

  class KeyboardDriver
    def initialize(harness); @harness = harness; end
    def state(keys)
      value = "\0" * 256
      keys.each { |code| value.setbyte(code, 0x80) }
      value
    end
    def tick(_form); snapshot([], []); end
    def snapshot(events, held)
      @harness.now += 0.02
      EltenAPI::KeyboardState.update(raw_state: state(held), events: events, now: @harness.now,
        pressed_implies_held: false, synthesize_repeats: false)
      $input_frame_serial = $input_frame_serial.to_i + 1
      $keyboard_state_frame_serial = $input_frame_serial
      $keyboard_state_frame_thread = Thread.current
      $activecontrols = []
    end
    def frame(form, events = [], held: [])
      snapshot(events, held)
      form.update
    end
  end

  class Harness
    attr_reader :clients, :channels, :surfaces, :audios, :forms, :replay, :members, :owner, :programs
    attr_accessor :now
    attr_reader :native_bus
    def initialize(players: %w[Alice Bob], owner: 'Alice', viewers: %w[Alice Bob Carol Watcher], connected: true, engine_factory: nil, bot_factory: nil, native: false, options: nil)
      @native_bus = NativeBus.new if native
      @owner, @members, @now = owner, (viewers + GameRoomParticipants.humans(players)).uniq, 0.0
      @engine_factory = engine_factory || ->(**args) { Engine.new(**args) }
      @bot_factory = bot_factory || ->(seat) { Bot.new(seat) }
      @clients, @channels, @surfaces, @audios, @forms, @programs = {}, {}, {}, {}, {}, {}
      @replay = Replay.new(players.dup, {options: {'mode' => 'deathmatch', 'frag_limit' => 10}.merge(options || {}), owner: owner,
        scores: Array.new(players.length, 0), deaths: Array.new(players.length, 0), kill_sequence: 0}, false)
      viewers.each { |name| add(name, connected: connected) }
    end
    def add(name, connected: true)
      @members << name unless @members.include?(name)
      @audios[name], @surfaces[name], @forms[name], @programs[name] = Audio.new, Surface.new, Form.new, Object.new
      @programs[name] = NativeProgram.new(@native_bus, name) if @native_bus
      factory = if @native_bus
        ->(**args) { @channels[name] = GameRoomDeathmatch::Channel.new(**args, work_factory: -> { @native_bus.work }, event_work_factory: -> { @native_bus.work }) }
      else
        ->(**args) { Channel.new(@channels, **args) }
      end
      client = GameRoomDeathmatch::Client.new(@programs[name], GameRoomGames::Deathmatch.new, clock: -> { @now }, audio: @audios[name],
        engine_factory: @engine_factory, bot_factory: @bot_factory,
        channel_factory: factory)
      client.bind_screen(session_id: 300, table_id: 20, owner: @owner, viewer: name, members: -> { @members })
      unless @native_bus
        @channels[name].connected = connected
        @channels[name].epoch = nil unless connected
      end
      client.start
      client.before_wait(@replay, name)
      client.attach_view(@forms[name], @surfaces[name])
      @clients[name] = client
    end
    def advance(count = 1, seconds: 0.04, names: @clients.keys)
      count.times do
        @now += seconds
        @native_bus&.finish
        names.each { |name| @clients.fetch(name).frame }
      end
    end
    def refresh
      @clients.each { |name, client| client.before_wait(@replay, name) }
    end
    def commit_join
      name = @clients.fetch(@owner).context_data['deathmatch_join']
      raise 'no pending join' unless name
      @replay.players << name
      @replay.state[:scores] << 0
      @replay.state[:deaths] << 0
      refresh
    end
    def commit_kill
      value = @clients.fetch(@owner).context_data['deathmatch_kill']
      raise 'no pending kill' unless value
      id, killer, victim = value.split(':').map(&:to_i)
      raise 'out-of-order kill' unless id == @replay.state[:kill_sequence] + 1
      @replay.state[:scores][killer] += 1
      @replay.state[:deaths][victim] += 1
      @replay.state[:kill_sequence] = id
      refresh
    end
    def inject(target, sender, body, kind: 'event', sequence: 1, epoch: nil, match: nil)
      channel = @channels.fetch(target)
      packet = {'v' => 1, 'm' => match || channel.match, 'e' => epoch || channel.epoch,
        'n' => sequence, 'a' => 0, 'k' => kind, 'd' => body}
      (kind == 'event' ? channel.events : channel.packets) << [sender, packet]
    end
    def close; @clients.each_value(&:close); end
  end
end
