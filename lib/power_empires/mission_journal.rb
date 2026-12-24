# frozen_string_literal: true
require 'json'
require_relative 'match'
require_relative 'commander'

module GameRoomPowerEmpires
  # Reproduce player decisions, not Ruby objects or a picture of the map.
  # Loading is incremental: a long mission must not block the ELTEN form.
  class MissionJournal
    MAX_ORDERS=32_768
    MAX_TICKS=1_382_400
    MAX_BYTES=4*1024*1024
    class Invalid < StandardError; end
    class Controller < Seat
      def initialize(journal,world)
        super(world,0)
        @journal=journal
      end
      def order(kind,ids,target=nil); @journal.issue(kind,ids,target); end
    end
    attr_reader :controller
    def initialize(world,layout,seed)
      @world,@layout,@seed=world,layout,seed
      @match=Match.new(world,['commander'])
      @controller=Controller.new(self,world)
      @rows=[]; @bytes=0
      @format=15
    end
    def issue(kind,ids,target)
      return :unavailable if @loading
      wire_ids=Match.wire_ids(kind,ids,target)
      return :selection unless wire_ids
      msg={'n'=>@world.summary(0)[:sequence]+1,'cmd'=>kind.to_s,'ids'=>wire_ids,'target'=>target}
      body=JSON.parse(JSON.generate(msg),max_nesting:8)
      result=@match.receive('commander',body)
      if @rows && @world.summary(0)[:sequence]==body['n']
        row=[@world.tick,body,result.last]
        @bytes+=JSON.generate(row).bytesize+1
        @rows.size>=MAX_ORDERS || @bytes>MAX_BYTES-1024 ? @rows=nil : @rows<<row
      end
      result.last.to_sym
    end
    def snapshot
      raise Invalid unless @rows && !@loading && @world.tick<=MAX_TICKS
      {'game'=>'power_empires','format'=>@format,'layout'=>@layout,'seed'=>@seed,'tick'=>@world.tick,'orders'=>@rows.dup}
    end
    def load(snapshot)
      d=snapshot
      raise Invalid unless d.is_a?(Hash) && d.fetch('game','power_empires')=='power_empires' && [5,6,7,8,9,10,11,12,13,14,15].include?(d['format']) && d.values_at('layout','seed')==[@layout,@seed] &&
        d['tick'].is_a?(Integer) && d['tick'].between?(0,MAX_TICKS) && d['orders'].is_a?(Array) && d['orders'].size<=MAX_ORDERS
      @bytes=JSON.generate(d).bytesize
      raise Invalid if @bytes>MAX_BYTES
      @end_tick,@rows=d.values_at('tick','orders'); @rows=@rows.dup
      last=0
      @rows.each_with_index do |row,i|
        raise Invalid unless row.is_a?(Array) && row.size==3 && row[0].is_a?(Integer) && row[0].between?(last,@end_tick) &&
          row[1].is_a?(Hash) && row[1]['n']==i+1 && Match::KINDS.key?(row[1]['cmd']) && row[2].is_a?(String) && row[2].bytesize<=32
        last=row[0]
      end
      @cursor=0; @loading=true
      @format=d['format']
      @world.legacy_order_rules! if @format<15
      @world.legacy_landings! if @format<14
      @world.legacy_coastal_rules! if @format<13
      @world.legacy_submarine_rules! if @format<12
      @world.legacy_air_sight! if @format<11
      @world.legacy_strategy_rules! if @format<10
      @world.legacy_repair_resumption! if @format<9
      @world.legacy_magic_rules! if @format<8
      @world.legacy_gathering_rules! if @format<7
      @world.legacy_worker_rules! if @format==5
      self
    end
    def loading?; !!@loading; end
    def advance(budget:32)
      budget.times do
        return true unless @loading
        row=@rows[@cursor]
        if row && row.first==@world.tick
          n,res=@match.receive('commander',row[1])
          raise Invalid unless res==row[2] && @world.summary(0)[:sequence]==n
          @cursor+=1
        elsif @world.tick<@end_tick && !@world.outcome
          @world.step
        elsif !row && @world.tick==@end_tick
          @world.take_activity(0); @world.take_events(0)
          @loading=false
          return true
        else
          raise Invalid
        end
        # A long step is indivisible. Yield only between complete journal
        # entries so a UI deadline cannot repeat or skip an order.
        break if block_given? && yield
      end
      false
    end
  end
end
