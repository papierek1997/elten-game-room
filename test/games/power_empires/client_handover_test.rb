# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../../lib/power_empires/client'
require_relative '../../../games/base'
require_relative '../../../games/power_empires'
require_relative '../../support/assertions'
singleton_class.prepend(GameRoomTest::Assertions)

# Whole clients over an in-memory relay. The public log is reduced to the
# actions that the table owner is allowed to append.
class ClientHandover
  P=GameRoomPowerEmpires
  PLAYERS=%w[Alice Bob Carol].freeze
  Replayed=Struct.new(:players,:state) do
    def finished?; false; end
    def history; []; end
  end
  Context=Struct.new(:table_owner,:local_data)
  class SilentBank
    def initialize(*,**); end
    def method_missing(name,*,**); name==:warm ? true : nil; end
    def respond_to_missing?(*); true; end
  end
  class Pipe
    attr_reader :epoch
    def initialize(bus,lane,name)
      @bus,@lane,@name,@events,@packets=bus,lane,name.downcase,[],{}
      @epoch="epoch-#{lane[0,8]}"
      bus[[lane,@name]]=self
    end
    attr_reader :events,:packets
    def connected?; true; end
    def enable_events(*,**); end
    def tick; end
    def close; @bus.delete([@lane,@name]) if @bus[[@lane,@name]].equal?(self); end
    def take_events; @events.shift(@events.size); end
    def take_packets; @packets.dup.tap { @packets.clear }; end
    def send_event(bytes,only:)
      @bus[[@lane,only.downcase]]&.events&.push([@name,JSON.parse(bytes)])
      true
    end
    def send(bytes,only:nil)
      peer=@bus[[@lane,only.to_s.downcase]]
      peer.packets[@name]=JSON.parse(bytes) if peer
      true
    end
  end

  attr_reader :clients,:state
  attr_accessor :owner, :paused
  def initialize
    @now,@owner,bus=0.0,'Alice',{}
    @game=GameRoomGames::PowerEmpires.new
    @state={options:@game.default_options.merge('map'=>'crossroads'),boot:nil,referee:nil}
    program=Object.new
    program.define_singleton_method(:read_json) { |_path,default:| default }
    program.define_singleton_method(:update_json) { |*,**| raise 'unexpected save' }
    program.define_singleton_method(:write_json) { |*| nil }
    @clients=PLAYERS.to_h do |name|
      client=P::Client.new(program,@game,clock:->{@now},channel_factory:->(match:,viewer:,**){ Pipe.new(bus,match,viewer) })
      client.bind_screen(session_id:1,table_id:1,owner:'Alice',viewer:name,members:->{PLAYERS})
      client.start
      [name,client]
    end
  end
  def sync
    replay=-> { Replayed.new(PLAYERS,@state.merge(owner:@owner)) }
    @clients.each do |name,client|
      client.update_table_control('__table_owner'=>@owner, '__frozen'=>@paused)
      client.before_wait(replay.call,name)
    end
    return unless (client=@clients[@owner])
    action=@game.automatic_action(replay.call,@owner,context:Context.new(@owner,client.context_data)) or return
    value=action['value']
    case action['action']
    when 'power_empires_begin' then @state.merge!(boot:value,generation:value,referee:@owner)
    when 'power_empires_referee' then @state.merge!(generation:value[16,16],receipt:value[32,32],referee:@owner)
    else @state[:interrupted]=true if value=='interrupted'
    end
  end
  def run(seconds)
    (seconds/0.05).round.times do |i|
      @now+=0.05
      sync if (i%5).zero?
      break if @state[:interrupted]
      @clients.each_value { |client| client.progress_frame(background:true) }
    end
  end
  def world(name); @clients[name]&.battle&.authority&.world; end
  def close; @clients.each_value(&:close); end
end
GameRoomPowerEmpires.send(:remove_const,:Bank)
GameRoomPowerEmpires.const_set(:Bank,ClientHandover::SilentBank)

# Paused wall time must not be replayed as four sudden world steps on resume.
table=ClientHandover.new
begin
  table.run(3)
  before=table.world('Alice').tick
  table.paused=true
  table.run(20)
  assert_equal(before,table.world('Alice').tick)
  host=table.clients['Alice'].battle.authority.seat(0)
  guest=table.clients['Bob'].battle.guest.seat
  seqs=[host.summary[:sequence],guest.summary[:sequence]]
  [host,guest].each do |seat|
    hall=seat.roster.find { |r| r[1]==:hall }.first
    assert_equal(:paused,seat.order(:rally,[hall],1),'The map accepted an order during a pause')
  end
  table.paused=false
  table.run(0.05)
  assert(table.world('Alice').tick-before<=1,'Resume ran a backlog of paused world time')
  table.run(1)
  assert((4..5).cover?(table.world('Alice').tick-before))
  assert_equal(seqs,2.times.map { |i| table.world('Alice').summary(i)[:sequence] })
  [host,guest].each do |seat|
    hall=seat.roster.find { |r| r[1]==:hall }.first
    assert_equal(seat==host ? :ok : :queued,seat.order(:rally,[hall],1))
  end
  table.run(1)
  # The real map consumes receipts on each frame. Check the world instead.
  assert_equal(seqs.map { |n| n+1 },2.times.map { |i| table.world('Alice').summary(i)[:sequence] })
  assert_equal([1,1],2.times.map { |i| table.world('Alice').factory(i,[host,guest][i].roster.find { |r| r[1]==:hall }.first)[:rally] })
ensure
  table.close
end

def handover
  table=ClientHandover.new
  table.run(30)
  world=table.world('Alice')
  assert(world.tick>100 && table.clients['Bob'].battle.guest.seat.ready?)
  table.owner='Bob'
  yield table,world,world.tick
ensure
  table&.close
end

handover do |table,_world,tick|
  table.run(10)
  assert(!table.state[:interrupted] && table.state[:referee]=='Bob' && table.world('Bob').tick>tick)
  assert(table.world('Alice').nil? && table.clients['Alice'].battle.guest.seat.ready?)
end
# Bob is replaced, or disconnects, before his receipt is public.
[false,true].each do |lost|
  handover do |table,world,tick|
    table.run(0.2)
    assert_equal('Alice',table.state[:referee])
    table.clients.delete('Bob').close if lost
    table.owner='Alice'
    table.run(10)
    assert(!table.state[:interrupted] && table.state[:referee]=='Alice')
    assert(table.world('Alice').equal?(world) && world.tick>tick,'the original battle continues')
    assert(table.clients['Carol'].battle.guest.seat.ready?)
    # The resumed battle can still be handed over later.
    table.owner='Carol'
    table.run(10)
    assert(!table.state[:interrupted] && table.state[:referee]=='Carol' && table.world('Carol').tick>tick)
  end
  handover do |table,_world,tick|
    table.run(0.2)
    assert_equal('Alice',table.state[:referee])
    table.clients.delete('Bob').close if lost
    table.owner='Carol'
    table.run(10)
    assert(!table.state[:interrupted] && table.state[:referee]=='Carol' && table.world('Carol').tick>tick)
    assert(table.clients['Alice'].battle.guest.seat.ready?)
  end
end
# Bob's receipt is public, but ownership moves on before he opens the battle.
%w[Alice Carol].each do |successor|
  handover do |table,_world,tick|
    table.run(0.3)
    assert_equal('Bob',table.state[:referee])
    assert(table.world('Bob').nil?)
    table.owner=successor
    table.run(10)
    assert(!table.state[:interrupted] && table.state[:referee]==successor && table.world(successor).tick>tick)
  end
end
puts 'Client handover: ownership may return or move on before the successor commits, and the original battle is kept.'
