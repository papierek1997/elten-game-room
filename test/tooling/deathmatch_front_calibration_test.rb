require 'open3'

script = File.expand_path('../support/deathmatch_front_calibration.py', __dir__)
output, status = Open3.capture2e(ENV.fetch('PYTHON', Gem.win_platform? ? 'py' : 'python3'), script)
puts output
raise 'Frontal native-mix calibration guard regressions failed' unless status.success?
puts 'PASS frontal calibration: signed delayed mixes, physical fallback and guarded strength interpolation'
