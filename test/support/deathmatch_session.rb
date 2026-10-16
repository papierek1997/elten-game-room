require_relative 'session_runner'
require_relative 'deathmatch_client'

module DeathmatchSessionTest
  class Harness < DeathmatchClientTest::Harness
    attr_reader :room, :runner, :game

    def initialize(users: %w[Alice Bob], bots: 0, options: {}, tournament_match: nil)
      @game = GameRoomGames::Deathmatch.new
      @room = NativeRoomHarness.new(game: @game, users: users, bots: bots, options: {'map' => 'arena'}.merge(options), tournament_match: tournament_match)
      @room.start
      @runner = runner_for(@room)
      super(players: @room.session['__players'], viewers: [], native: true, options: options,
        engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
      @replay = @room.replay(@owner)
      users.each { |name| add(name) }
    end

    def add(name, connected: true)
      @members << name unless @members.include?(name)
      @programs[name] = DeathmatchClientTest::NativeProgram.new(@native_bus, name)
      @audios[name], @surfaces[name], @forms[name] = DeathmatchClientTest::Audio.new, DeathmatchClientTest::Surface.new, DeathmatchClientTest::Form.new
      client = GameRoomDeathmatch::Client.new(@programs[name], @game, clock: -> { @now }, audio: @audios[name],
        transport: @room.transports.fetch(name), bot_factory: ->(seat) { DeathmatchClientTest::Bot.new(seat) },
        channel_factory: ->(**args) { @channels[name] = GameRoomDeathmatch::Channel.new(**args,
          work_factory: -> { @native_bus.work }, event_work_factory: -> { @native_bus.work }) })
      client.bind_screen(session_id: @room.session['__id'], table_id: @room.table['__id'], owner: @owner, viewer: name, members: -> { @members })
      client.start
      @clients[name] = client
      refresh
      client.attach_view(@forms[name], @surfaces[name])
    end

    def refresh
      @clients.each do |name, client|
        snapshot = @room.repositories.fetch(name).snapshot_for(@room.session)
        replay = @game.replay(snapshot.session, snapshot.events, @room.repositories.fetch(name))
        client.update_table_control(snapshot.session)
        client.before_wait(replay, name)
        @replay = replay if name == @owner
      end
    end

    def advance(count = 1, seconds: 0.04, names: @clients.keys, execute: true)
      count.times do
        @now += seconds
        @native_bus.finish
        if execute
          snapshot = @room.repositories.fetch(@owner).snapshot_for(@room.session)
          context = GameRoomGames::ActionContext.new(local_data: @clients.fetch(@owner).context_data)
          @runner.publish_view(session: snapshot.session, replay: @room.replay(@owner), busy: false, context: context)
          step(@room, @runner, @owner)
          refresh
        end
        names.each { |name| @clients.fetch(name).frame }
        Thread.pass
      end
    end

    def leave(name)
      @clients.delete(name)&.close
      @members.delete(name)
      @room.as(name) { @room.transports.fetch(name).deactivate_table(table_id: @room.table['__id']) }
      advance(3)
    end

    def enter(name, invited: false)
      @room.add_client(name) unless @room.transports.key?(name)
      joined = if invited
        @room.transports.fetch(@owner).invite_user(table_id: @room.table['__id'], user: name, metadata: {'invitation_id' => 123})
        @room.as(name) do
          @room.transports.fetch(name).establish_membership(table_id: @room.table['__id'], owner: @owner,
            capacity: 8, user: name, table: @room.table, invitation_id: 123)
        end
      else
        @room.join(name)
      end
      assert(joined, "Native membership failed for #{name}: #{@room.core.participants.length} humans already connected")
      add(name)
      advance(100)
    end

    def close
      super
      @runner.close
    end
  end
end
