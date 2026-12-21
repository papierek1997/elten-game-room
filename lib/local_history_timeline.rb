# frozen_string_literal: true
require_relative 'game_history_navigation'

module GameRoomHistory
  # Private realtime notices have no native stack record. Anchor each new
  # notice after the latest received public entry once, not after every refresh.
  # The client owns their identity and lifetime; no messages are sent to chat.
  class LocalTimeline
    def initialize
      @anchors=[]
    end

    def merge(entries,local)
      if local.empty?
        @anchors=[]
        return entries
      end
      @anchors=@anchors.first(local.size)
      last=entries.last&.order_key || [0,entries.size,0,entries.size]
      while @anchors.size<local.size
        @anchors<<[last[0],last[1],2,@anchors.size].freeze
      end
      ordered=entries.map.with_index { |entry,i| [entry.order_key || [0,i+1,0,i],entry] }
      local.each_with_index do |entry,i|
        ordered<<[@anchors[i],Entry.new(text:entry.text,category:entry.category,order_key:@anchors[i])]
      end
      ordered.sort_by!(&:first).map!(&:last)
    end
  end
end
