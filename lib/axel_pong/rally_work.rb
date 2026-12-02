require_relative '../game_room_background'

module GameRoomPong
  # Reliable returns still go through EventChannel's ordered, generation-checked
  # lane. Reuse one managed native task during a rally instead of constructing a
  # thread on the frame that plays each hit. Never reserve it indefinitely.
  class RallyWork
    IDLE = 12.0

    def initialize(driver: GameRoomBackground::Work.new, idle: IDLE)
      @driver, @idle = driver, idle
      @lock, @wake = Mutex.new, ConditionVariable.new
      @driver.managed_resources.manage(self) { stop }
    end

    def warm; service(warm: true); end

    def start(&job)
      raise ArgumentError, 'operation is required' unless job
      @lock.synchronize do
        return false if @closed || @busy
        @busy, @job = true, job
        @wake.signal
      end
      service
      true
    end

    def busy?
      service
      @lock.synchronize { !!@busy }
    end

    def take
      service
      @lock.synchronize do
        result, @result = @result, nil
        @busy = false if result
        result
      end
    end

    def close
      stop
      @driver.close
    end

    private

    def stop
      @lock.synchronize do
        @closed, @busy = true, false
        @job = @result = nil
        @wake.broadcast
      end
    end

    # Called by the channel owner only. The existing native FIFO still owns
    # admission; a full pool leaves the pending intention intact for its tick.
    def service(warm: false)
      return if @lock.synchronize { @closed || @running || (!warm && !@job) }
      if @scheduled
        outcome = @driver.take
        return unless outcome
        @scheduled = false
        if outcome[1]
          @lock.synchronize do
            @result, @job = [nil, outcome[1]], nil if @busy && !@result && !@closed
          end
          return
        end
      end
      @scheduled = GameRoomBackground.admit(@driver) { run_burst }
    end

    def run_burst
      @lock.synchronize { @running = true }
      loop do
        job = @lock.synchronize do
          return if @closed
          @wake.wait(@lock, @idle) unless @job
          return if @closed || !@job
          current, @job = @job, nil
          current
        end
        begin
          result = [job.call, nil]
        rescue StandardError => error
          result = [nil, error]
        end
        @lock.synchronize { @result = result unless @closed }
      end
    ensure
      @lock.synchronize { @running = false }
    end
  end
end
