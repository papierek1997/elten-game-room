require 'open3'

script = File.expand_path('../support/deathmatch_echo_calibration.py', __dir__)
output, status = Open3.capture2e(ENV.fetch('PYTHON', Gem.win_platform? ? 'py' : 'python3'), script)
puts output
raise 'Offline echo calibration guard regressions failed' unless status.success?
puts 'PASS offline echo calibration: noise floor, cap, per-asset peak bounds and neutral defaults'
