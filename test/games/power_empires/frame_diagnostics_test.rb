require_relative '../../../lib/power_empires/frame_diagnostics'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
now=0.0
probe=GameRoomPowerEmpires::FrameDiagnostics.new(clock:->{now})
probe.begin_frame(10)
probe.measure('audio_loading') { now+=0.02 }
assert_equal([],probe.report[:stalls])
probe.measure('simulation_and_presentation') { now+=2.0 }
probe.begin_frame(11)
rows=probe.report[:stalls]
assert_equal(%w[simulation_and_presentation between_frames],rows.map { |r| r[:phase] })
assert_equal(2000.0,rows.first[:milliseconds])
100.times { |i| now+=1;probe.begin_frame(i+12) }
assert_equal(64,probe.report[:stalls].size)
probe.report[:stalls].clear
assert_equal(64,probe.report[:stalls].size)
puts 'RTS stall diagnostics distinguish work from frame gaps and retain only 64 records.'
