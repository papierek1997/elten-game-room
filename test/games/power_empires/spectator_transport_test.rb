# frozen_string_literal: true
require_relative '../../../lib/power_empires/table_battle'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

# Three independently addressed clients use the actual Radio framing,
# multipart replies, GuestBattle lifecycle and authority, with controllable loss.
class SpectatorTestChannel
  attr_accessor :epoch,:drop
  attr_reader :events,:packets
  def initialize(bus,name)
    @bus,@name,@epoch,@events,@packets=bus,name,'observer-epoch',[],{}
    bus[name]=self
  end
  def enable_events(*,**);end
  def connected?;!@closed;end
  def tick;end
  def take_events;@events.shift(@events.size);end
  def take_packets;p=@packets;@packets={};p;end
  def send_event(bytes,only:)
    packet=GameRoomRealtime::Protocol.decode(bytes,match:'observer-wire',epoch:@epoch)
    raise 'Invalid event packet' unless packet
    return true if @drop
    @bus.fetch(only).events<<[@name,packet]
    true
  end
  def send(bytes,only:)
    packet=GameRoomRealtime::Protocol.decode(bytes,match:'observer-wire',epoch:@epoch)
    raise 'Invalid audio packet' unless packet
    @bus.fetch(only).packets[@name.downcase]=packet
    true
  end
  def close;@closed=true;end
end
class SpectatorTestField
  attr_reader :seat
  def initialize(seat);@seat=seat;end
  def remote_frame(**);end
  def listener_sector;0;end
  def receive_notices(*,**);end
end
r=GameRoomPowerEmpires
[false,true].each do |enabled|
  now=0.0
  bus={}
  host_channel=SpectatorTestChannel.new(bus,'Ref')
  guest_channel=SpectatorTestChannel.new(bus,'Coach')
  player_channel=SpectatorTestChannel.new(bus,'Bob')
  fields=[];waiting=[];results=[];published=[]
  factory=->(seat,_mix) {SpectatorTestField.new(seat)}
  host=r::TableBattle.new(program:Object.new,match_key:'observer-wire',owner:'Ref',viewer:'Ref',
    accounts:%w[Alice Bob],layout: :crossroads,seed:10,members:->{%w[Ref Coach Alice Bob]},
    make_field:factory,on_field:->(f){fields<<f},on_spectator:->{waiting<<true},
    on_result:->(v){results<<v},publish_result:->(v){published<<v},channel:host_channel,
    clock:->{now},spectators:enabled)
  guest_radio=r::Radio.new(guest_channel,match_key:'observer-wire',owner:'Ref',viewer:'Coach',clock:->{now})
  guest=r::GuestBattle.new(guest_radio,clock:->{now},make_field:factory,
    ready:->(f){fields<<f},finished:->(v){results<<v},spectator:->{waiting<<true})
  player_radio=r::Radio.new(player_channel,match_key:'observer-wire',owner:'Ref',viewer:'Bob',clock:->{now})
  player=r::RemoteSeat.new(player_radio,clock:->{now})
  pump=->(count=40) do
    count.times { host.frame;guest.frame;player_radio.tick;player.refresh;now+=0.1 }
  end
  pump.call
  assert_equal(1,player.number)
  assert_equal(enabled,guest.seat.ready?)
  assert_equal(enabled,!!host.field,'Observer host did not follow its own table setting')
  assert_equal(enabled,!!guest.field,'Guest map visibility differs from the table setting')
  assert_equal(enabled ? 0 : 2,waiting.size,'Waiting view repeated each frame')
  if enabled
    assert(fields.all? { |f| f.seat.number.nil? && f.seat.roster.empty? })
    enemy=host.authority.world.roster(1).first[2]
    guest.seat.survey(enemy);pump.call
    assert_equal(:visible,guest.seat.survey(enemy)[:visibility])
    guest.seat.set_spectator_perspective(0);pump.call
    assert_equal(host.authority.world.survey(0,enemy)[:visibility],guest.seat.survey(enemy)[:visibility])
    # Dropped queries recover without restarting the battle or creating a seat.
    guest_channel.drop=true
    guest.seat.set_spectator_perspective(nil);pump.call(10)
    guest_channel.drop=false
    pump.call(300)
    assert_equal(:visible,guest.seat.survey(enemy)[:visibility])
    assert_equal(2,fields.size,'Recovery recreated the field/opening')
    guest_channel.epoch=host_channel.epoch=player_channel.epoch='new-observer-epoch'
    pump.call
    assert(guest.seat.spectating? && guest.seat.number.nil?,'Reconnect assigned a player seat')
  end
  # A guest participant can surrender and remain connected; only the host publishes.
  assert_equal(:queued,player.order(:resign,[]))
  pump.call
  assert_equal([],host.authority.world.roster(1))
  assert_equal([0],published)
  assert_equal([0,0],results)
  assert(guest_radio.ready && player_radio.ready,'Surrender disconnected the table')
  host.close;guest.close;player_radio.close
end
now=0.0
bus={}
host_channel=SpectatorTestChannel.new(bus,'Ref')
player_channel=SpectatorTestChannel.new(bus,'Bob')
host=r::TableBattle.new(program:Object.new,match_key:'observer-wire',owner:'Ref',viewer:'Ref',
  accounts:['bot:AI','Bob'],bots:{0=>:easy},layout: :crossroads,seed:10,members:->{%w[Ref Bob]},
  make_field:->(seat,_mix){SpectatorTestField.new(seat)},on_field:->(*){},on_spectator:->{},
  on_result:->(*){},publish_result:->(*){},channel:host_channel,clock:->{now})
radio=r::Radio.new(player_channel,match_key:'observer-wire',owner:'Ref',viewer:'Bob',clock:->{now})
player=r::RemoteSeat.new(radio,clock:->{now})
pump=-> { 50.times { host.frame;radio.tick;player.refresh;now+=0.1 } }
pump.call
assert(player.practice_allowed?,'Sole human guest was denied practice view')
far=host.authority.world.roster(0).first[2]
player.survey(far)
player.set_practice_view(true)
pump.call
assert_equal(:visible,player.survey(far)[:visibility],'Remote practice request did not reach the authority')
assert(!player.roster.empty? && player.number==1,'Practice converted active player into spectator')
player.set_practice_view(false)
pump.call
assert_equal(host.authority.world.survey(1,far)[:visibility],player.survey(far)[:visibility])
host.close;radio.close
puts 'Observer transport: host/late guest/player, on/off, multipart fog, loss, epoch recovery, retained table and single result passed.'

# A defeated participant keeps their authenticated identity while reading an
# ally through the actual Radio/RemoteSeat paging and reconnect lifecycle.
now=0.0;bus={}
host_channel=SpectatorTestChannel.new(bus,'Ref')
player_channel=SpectatorTestChannel.new(bus,'Bob')
host=r::TableBattle.new(program:Object.new,match_key:'observer-wire',owner:'Ref',viewer:'Ref',
  accounts:%w[Alice Bob Enemy],teams:[0,0,1],layout: :m1,seed:10,members:->{%w[Ref Alice Bob Enemy]},
  make_field:->(seat,_mix){SpectatorTestField.new(seat)},on_field:->(*){},on_spectator:->{},
  on_result:->(*){},publish_result:->(*){},channel:host_channel,clock:->{now})
radio=r::Radio.new(player_channel,match_key:'observer-wire',owner:'Ref',viewer:'Bob',clock:->{now})
player=r::RemoteSeat.new(radio,clock:->{now})
pump=->(n=80) { n.times { host.frame;radio.tick;player.refresh;now+=0.1 } }
pump.call
world=host.authority.world
12.times { world.send(:create,0,:crypt,world.roster(0).first[2]) }
assert_equal(:queued,player.order(:resign,[]))
pump.call
assert(player.eliminated?)
assert_equal(1,player.number,'Observation changed the sender identity')
assert_equal(0,player.observation_target)
assert_equal(world.roster(0),player.roster,'Allied roster did not survive real Radio paging')
assert_equal(:unavailable,player.order(:stop,[player.roster.first[0]]))
assert(!player.set_observation_target(2),'Enemy army became selectable')
player_channel.epoch=host_channel.epoch='allied-reconnect'
pump.call
assert_equal(world.roster(0),player.roster,'Reconnect lost the allied view')
assert_equal([nil,:surrender,nil],player.participant_fates)
host.close;radio.close
