# frozen_string_literal: true
require_relative 'world'
module GameRoomRTS
  # The authority supplies this seat's notices, not the whole world's log.
  # Keep interesting places for review, and never queue a spoken backlog.
  class Alerts
    KEEP = 16
    PRIORITY = {under_attack:5,lost:4,depleted:3,queue_failed:3,no_launch_space:3,researched:2,built:1}.freeze
    def self.report?(kind,value)
      PRIORITY.key?(kind) && (kind!=:lost || World::BUILDINGS.key?(value))
    end
    def initialize
      @log,@cooldowns,@cursor,@last_speech=[],{},nil,-64
    end
    def ingest(notices,tick:,audible:true)
      @cooldowns.delete_if { |_k,at| tick-at >= 32 }
      new_places={}
      notices.each do |at,kind,sector,value,amount|
        next unless Alerts.report?(kind,value)
        next unless at.is_a?(Integer) && at<=tick && sector.is_a?(Integer)
        key=[kind,sector]
        if (old=new_places[key])
          old[4]+=amount
        elsif !@cooldowns.key?(key)
          new_places[key]=[at,kind,sector,value,amount]
        end
      end
      new_places.each do |key,entry|
        @log.delete_if { |line| line[1]==entry[1] && line[2]==entry[2] }
        @log << entry
        @cooldowns[key]=tick
      end
      @log.shift([@log.size-KEEP,0].max)
      @cursor=nil unless new_places.empty?
      return unless audible
      best = new_places.values.select { |row| tick-row[0]<=6 }.max_by { |row| [PRIORITY.fetch(row[1]),row[0]] }
      return unless best
      gap = best[1]==:under_attack ? 4 : 12
      return if tick-@last_speech < gap
      @last_speech=tick
      best.dup
    end
    def any?; !@log.empty?; end
    def browse(direction)
      return unless any?
      @cursor = if @cursor.nil?
        direction.negative? ? @log.size-1 : 0
      else
        (@cursor+direction).clamp(0,@log.size-1)
      end
      @log[@cursor].dup
    end
  end
end
