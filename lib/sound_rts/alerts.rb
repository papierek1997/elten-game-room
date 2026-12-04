# frozen_string_literal: true
require_relative 'world'
module GameRoomRTS
  # The authority supplies this seat's notices, not the whole world's log.
  # History and speech have separate lifetimes: quiet/expired announcements
  # must not erase completed work. Each channel retains its own bounded view.
  class Alerts
    KEEP = 64
    ALL_KEEP = 128
    PENDING_KEEP = 16
    CHANNELS = {
      all:nil,
      economy:%i[posts_full transport_full built trained researched retrofitted queue_failed no_launch_space unload_blocked],
      combat:%i[spell sector_progress attack under_attack offensive sector_secured sector_defended sector_harassed lost losses eliminated surrender defeat fire panic retreat spell_failed],
      alerts:%i[sector_harassed attack under_attack depleted lost losses eliminated surrender defeat fire panic retreat]
    }.freeze
    PRIORITY = {posts_full:3,transport_full:3,spell:0,sector_progress:4,defeat:7,surrender:6,eliminated:6,losses:6,panic:5,fire:4,retreat:4,spell_failed:3,retrofitted:2,attack:5,under_attack:5,offensive:4,sector_secured:4,sector_defended:4,sector_harassed:5,lost:6,depleted:3,queue_failed:3,no_launch_space:3,unload_blocked:3,researched:2,built:1,trained:1}.freeze
    # :losses is assembled by each listener from individual :lost notices.
    WIRE_KINDS=(PRIORITY.keys-[:losses]).to_h { |kind| [kind.to_s,kind] }.freeze
    URGENT=%i[sector_harassed defeat surrender eliminated lost losses attack under_attack panic fire retreat].freeze
    LOSS_WINDOW=16 # Four simulation seconds, at every game speed.
    SPELL_WINDOW=4
    LOSS_SPEECH_INTERVAL=3.0 # Speech readability uses wall time, not simulation ticks.
    TTL=32
    ECONOMY_TTL=12
    attr_reader :channel
    def self.report?(kind,value)
      PRIORITY.key?(kind) && (kind!=:lost || World::BUILDINGS.key?(value) || World::TROOPS.key?(value))
    end
    def initialize(clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @clock=clock
      @last_loss_speech=-Float::INFINITY
      @loss_pending={}
      @logs=CHANNELS.to_h { |name,_| [name,[]] }
      @log=@logs.fetch(:all)
      @channel=:all
      @cursors,@cooldowns,@seen,@pending={},{},{},{}
      @loss_groups={}
      @spell_groups={}
      @last_speech=-64
      @last_urgent=-64
      @quiet_until=-1
      @latencies={received:0,max_delivery_ticks:0,max_speech_wait_ticks:0}
    end
    def diagnostics; @latencies.dup; end
    def user_input(tick); @quiet_until=tick+2; end
    def ingest(notices,tick:,audible:true)
      @cooldowns.delete_if { |_k,at| tick-at >= 32 }
      now=@clock.call
      @spell_groups.delete_if { |_,row| tick-row[0]>SPELL_WINDOW }
      incoming={}
      notices.each do |at,kind,sector,value,amount|
        next unless Alerts.report?(kind,value)
        next unless at.is_a?(Integer) && at<=tick && sector.is_a?(Integer)
        key=[at,kind,sector,value]
        if (old=incoming[key])
          old[4]+=amount
        else
          incoming[key]=[at,kind,sector,value,amount]
        end
      end
      incoming.sort_by { |_,entry| entry[0] }.each do |key,entry|
        next if @seen.key?(key)
        @latencies[:received]+=1
        @latencies[:max_delivery_ticks]=[@latencies[:max_delivery_ticks],tick-entry[0]].max
        @seen[key]=true
        @seen.shift while @seen.size>ALL_KEEP*2
        if entry[1]==:spell
          spell_key=entry[2,2]
          if (group=@spell_groups[spell_key]) && entry[0]-group[0]<=SPELL_WINDOW
            group[4]+=entry[4]
            next
          end
          @spell_groups[spell_key]=entry
        end
        if entry[1]==:lost
          # Keep unspoken counts separate from history. A later history window
          # must neither repeat spoken losses nor drop losses during throttling.
          if audible && tick-entry[0]<=6
            pending=(@loss_pending[entry[2]] ||= [[entry[0],:losses,entry[2],{},1],now])
            pending[0][3][entry[3]]=pending[0][3].fetch(entry[3],0)+entry[4]
            pending[1]=now
          end
          if (group=@loss_groups[entry[2]]) && (entry[0]-group[0]).between?(0,LOSS_WINDOW-1)
            group[3][entry[3]]=group[3].fetch(entry[3],0)+entry[4]
            next
          end
          entry=[entry[0],:losses,entry[2],{entry[3]=>entry[4]},1]
          @loss_groups[entry[2]]=entry
          @loss_groups.shift while @loss_groups.size>ALL_KEEP
        end
        CHANNELS.each do |name,kinds|
          next if kinds && !kinds.include?(entry[1])
          rows=@logs.fetch(name)
          position=rows.bsearch_index { |row| row[0]>entry[0] } || rows.size
          rows.insert(position,entry)
          rows.shift while rows.size>(name==:all ? ALL_KEEP : KEEP)
        end
        # Only repeated attack speech is throttled. Two distinct research
        # completions in one sector are always separate history/pending entries.
        attack=%i[attack under_attack].include?(entry[1])
        speech_key=attack ? [:attack,entry[2]] : key
        next if attack && @cooldowns.key?(speech_key)
        @cooldowns[speech_key]=tick if attack
        # Training already has its own sound. Retain the completed recruit
        # for browsing without adding a spoken line for every recruit.
        @pending[key]=entry if audible && tick-entry[0]<=6 && !%i[trained spell losses].include?(entry[1])
      end
      select_notice(tick,now,audible)
    end

    private def select_notice(tick,now,audible)
      @pending.delete_if do |_,row|
        lifetime=URGENT.include?(row[1]) ? 8 : (CHANNELS[:economy].include?(row[1]) ? ECONOMY_TTL : TTL)
        tick-row[0]>lifetime
      end
      @pending.shift while @pending.size>PENDING_KEEP
      @loss_pending.delete_if do |_,pending|
        row,at,ready_at=pending
        pending[2]=ready_at=now if !ready_at && tick-row[0]>=LOSS_WINDOW
        ready_at && now-[ready_at,at].max>8
      end
      @loss_pending.shift while @loss_pending.size>PENDING_KEEP
      unless audible
        @pending.clear
        @loss_pending.clear
        return
      end
      candidates=@pending.dup
      if now-@last_loss_speech>=LOSS_SPEECH_INTERVAL
        @loss_pending.each do |sector,(row,_)|
          candidates[[:losses,sector]]=row if tick-row[0]>=LOSS_WINDOW
        end
      end
      key,best=candidates.max_by { |_,row| [%i[defeat surrender eliminated].include?(row[1]) ? 1 : 0,PRIORITY.fetch(row[1]),-row[0]] }
      return unless best
      critical=%i[defeat surrender eliminated].include?(best[1])
      urgent=URGENT.include?(best[1])
      return if tick<@quiet_until && !urgent
      return if !critical && (urgent ? tick-@last_urgent<4 : tick-@last_speech<12)
      @last_speech=tick
      @last_urgent=tick if urgent
      @pending.delete(key)
      if best[1]==:losses
        @loss_pending.delete(best[2])
        @last_loss_speech=now
      end
      @latencies[:max_speech_wait_ticks]=[@latencies[:max_speech_wait_ticks],tick-best[0]].max
      # Old attack/building-loss speech cannot explain more than defeat and
      # must not cut off its message. Every entry remains in channel history.
      if best[1]==:defeat
        @pending.clear
        @loss_pending.clear
      end
      copy_entry(best)
    end
    def select_channel(name)
      raise ArgumentError,'unknown event channel' unless CHANNELS.key?(name)
      @channel=name
    end
    def cycle_channel(direction)
      names=CHANNELS.keys
      select_channel(names[(names.index(@channel)+direction)%names.size])
    end
    def any?; !@logs.fetch(@channel).empty?; end
    def browse(direction)
      return unless any?
      rows=@logs.fetch(@channel)
      cursor=rows.index { |row| row.equal?(@cursors[@channel]) }
      index = if cursor.nil?
        direction.negative? ? rows.size-1 : 0
      else
        cursor+direction
      end
      return unless index.between?(0,rows.size-1)
      @cursors[@channel]=rows[index]
      copy_entry(rows[index])
    end
    private def copy_entry(row)
      copy=row.dup
      copy[3]=copy[3].dup if copy[3].is_a?(Hash)
      copy
    end
  end
end
