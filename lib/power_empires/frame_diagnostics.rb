# frozen_string_literal: true
module GameRoomPowerEmpires
  # Bounded evidence for intermittent stalls; no speech, per-frame file writes,
  # unit dumps or account names. A gap is distinct from work inside the frame.
  class FrameDiagnostics
    LIMIT=64
    def initialize(clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @clock,@rows=clock,[]
    end
    def begin_frame(tick)
      now=@clock.call
      record('between_frames',tick,now-@last) if @last && now-@last>=0.5
      @last=now
      @tick=tick
    end
    def measure(phase)
      start=@clock.call
      yield
    ensure
      elapsed=@clock.call-start
      record(phase,@tick,elapsed) if elapsed>=0.1
    end
    def report; {format:1,stalls:@rows.map(&:dup)}; end
    private
    def record(phase,tick,seconds)
      @rows.shift if @rows.size>=LIMIT
      @rows<<{phase:phase,tick:tick,milliseconds:(seconds*1000).round(2)}
    end
  end
end
