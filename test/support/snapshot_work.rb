module GameRoomTest
  # Count checks on old entries in the immutable log builder itself. This
  # leaves the reducer free to authenticate and inspect the new move.
  module SnapshotWork
    def self.without_prefix_walk
      comparisons = 0
      guard = 0
      meter = TracePoint.new(:call, :return, :c_call) do |event|
        if event.event == :c_call
          comparisons += 1 if event.method_id == :equal? && (guard.positive? || File.basename(event.path) == 'game_snapshot.rb')
        elsif %i[matching_prefix_length append_only?].include?(event.method_id)
          guard += event.event == :call ? 1 : -1
        end
      end
      result = meter.enable { yield }
      raise "An ordinary append compared #{comparisons} old snapshot entries" if comparisons > 4
      result
    end
  end
end
