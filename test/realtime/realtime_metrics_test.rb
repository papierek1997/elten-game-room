require_relative "../../lib/realtime/metrics"
require_relative "../support/manual_work"
def assert(value, message); raise message unless value; end
module Log
  def self.lines; @lines ||= []; end
  def self.debug(message); lines << message; end
end
now = 0.0
endpoint = Object.new
def endpoint.closed?; false; end
def endpoint.latency; 0.025; end
def endpoint.fast_path?; true; end
work = GameRoomTest::ManualWork.new
metrics = GameRoomRealtime::Metrics.new(clock: -> { now }, report_work: work)
metrics.observe(:queue_wait, 0.008)
metrics.observe(:send_rpc, 0.123)
metrics.observe(:receive_wait, 0.016)
1000.times do
  now += 0.008
  metrics.tick(endpoint: endpoint, role: 'guest', generation: 2)
end
assert(Log.lines.empty?, 'metrics performed per-frame logging')
now = 10.1
metrics.tick(endpoint: endpoint, role: 'guest', generation: 2)
assert(Log.lines.empty? && work.busy?, 'metrics wrote the log on the frame instead of submitting it')
work.finish
line = Log.lines.fetch(0)
assert(line.include?('relay_udp_rtt_ms=25') && line.include?('send_rpc_max_ms=123') &&
  line.include?('queue_wait_max_ms=8') && line.include?('receive_wait_max_ms=16'), 'separate latency measures lost their meanings')
def endpoint.fast_path?; false; end
now = 20.2
metrics.tick(endpoint: endpoint, role: 'guest', generation: 2)
now = 31
metrics.observe(:queue_wait, 0.321)
metrics.tick(endpoint: endpoint, role: 'guest', generation: 2)
# Simulate a disk write that stayed pending for the whole interval: routine
# ticks must continue, with no second reporting job queued on this worker.
assert(Log.lines.size == 1 && work.busy?, 'slow log sender interrupted ticks or ran on the frame')
work.finish
assert(Log.lines.last.include?('relay_udp_rtt_ms=unavailable'), 'stale UDP RTT presented as current TCP ping')
assert(Log.lines.last.include?('send_rpc_max_ms=unavailable'), 'metrics reused an old reporting window')
assert(!Log.lines.last.include?('queue_wait_max_ms=321'), 'pending log was overwritten by a newer sample')
now = 42
metrics.tick(endpoint: endpoint, role: 'guest', generation: 2)
work.finish
assert(Log.lines.size == 3 && !Log.lines.last.include?('queue_wait_max_ms=321'), 'a late report backlogged against subsequent windows')
metrics.close
assert(work.instance_variable_get(:@closed), 'channel diagnostics kept their worker after closing')
puts 'PASS sparse diagnostics: cached relay RTT, no synchronous disk wait or backlog, distinct queue/RPC/UI durations'
