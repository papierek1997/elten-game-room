require_relative '../../support/assertions'
require_relative '../../support/native_tasks'
require_relative '../../../lib/axel_pong/rally_work'
require_relative '../../../lib/realtime/operation'

include GameRoomTest::Assertions

def rally_result(work)
  Timeout.timeout(3) do
    loop do
      value = work.take
      return value if value
      Thread.pass
    end
  end
end

runtime = TestTaskRuntime.new('pong-return-burst')
driver = GameRoomBackground::Work.new(runtime: runtime)
sender = GameRoomPong::RallyWork.new(driver: driver, idle: 0.1)
entered, release = Queue.new, Queue.new
others = []
begin
  sender.warm
  assert(!sender.busy?, 'warmth must not masquerade as an outstanding return')
  assert(sender.start { entered << Thread.current; release.pop; :first })
  thread = Timeout.timeout(3) { entered.pop } # no second game tick
  assert(thread != Thread.current)
  assert(!sender.start { raise 'overwrote the first return' })
  release << true
  assert_equal([:first, nil], rally_result(sender))
  assert(sender.start { Thread.current })
  assert_equal([thread, nil], rally_result(sender), 'another native thread was created for the second return')
  sender.start { raise IOError, 'network' }
  value, error = rally_result(sender)
  assert(value.nil? && error.is_a?(IOError), 'native error lost')

  wait_background_work(driver) # the idle burst really ends, not just its last RPC
  assert(sender.start { Thread.current })
  replacement, error = rally_result(sender)
  assert(!error && replacement != thread, 'expired worker did not free its slot or restart')
  sender.close
  assert(!sender.busy? && !sender.start { raise 'closed send' })

  # With four native tasks occupied the pending return stays ordered, does
  # not block the caller, and cannot start its RPC after epoch invalidation.
  4.times do
    work = GameRoomBackground::Work.new(runtime: runtime)
    work.start { entered << :busy; release.pop }
    others << work
  end
  Timeout.timeout(3) do
    4.times do
      while entered.empty?
        others.each(&:busy?)
        Thread.pass
      end
      entered.pop
    end
  end
  factory = -> { GameRoomPong::RallyWork.new(driver: GameRoomBackground::Work.new(runtime: runtime)) }
  lane = GameRoomRealtime::Operation.new(clock: -> { 1.0 }, factory: factory)
  calls = Queue.new
  assert(lane.start(:old) { calls << :obsolete })
  lane.cancel
  assert(lane.start(:new) { calls << :new; :sent })
  4.times { release << true }
  assert_equal([:sent, nil, :new], rally_result(lane))
  assert_equal(:new, calls.pop(true))
  assert(calls.empty?, 'cancelled write was retried')

  # Teardown wakes an idle task immediately; an RPC already executing is
  # allowed to finish once without publishing a result into a closed runtime.
  lane.start(:last) { entered << :running; release.pop; calls << :once }
  Timeout.timeout(3) { entered.pop }
  runtime.close
  release << true
  Timeout.timeout(3) { assert_equal(:once, calls.pop) }
  assert(!lane.take && calls.empty?)
ensure
  6.times { release << true }
  lane&.close
  sender.close
  others.each(&:close)
  runtime.close
end
puts 'PASS Pong: reuse between edge hits, idle release, native quota, ordered cancellation and teardown'
