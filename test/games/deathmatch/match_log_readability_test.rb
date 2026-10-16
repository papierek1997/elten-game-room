require 'json'
require 'tmpdir'
require_relative '../../../lib/deathmatch/match_log_storage'
require_relative '../../../lib/game_participants'
require_relative '../../support/localization'

failures = []
check = lambda do |condition, message|
  puts "#{condition ? 'PASS' : 'FAIL'} #{message}"
  failures << message unless condition
end
fixture = ARGV.first || File.expand_path('../../fixtures/deathmatch/mid_match_log.json', __dir__)
log = JSON.parse(File.binread(fixture))
original = Marshal.dump(log)
GameRoomTestLocalization.use_language('pl')
report = GameRoomDeathmatch::MatchLogReport.new(log).text
bot_name = GameRoomParticipants.display_name(log.fetch('roster')[1].fetch('name'))
check.call(report.include?("Miejsce 2, #{bot_name} (komputer, Trudny): zabójstwa 2, śmierci 3."),
  'Named bots use the in-game name, localized kind and existing difficulty label')
check.call(report.include?("Miejsce 1, #{log.dig('roster', 0, 'name')}: zabójstwa 10, śmierci 2."),
  'Human names and scores are unchanged')
check.call(!report.include?('bot:') && report.include?('(komputer, Normalny)'), 'Other bots also have readable names and levels')
check.call(report.include?('zadane 920, otrzymane 195.') && report.include?('zadane 0, otrzymane 272.'),
  'Whole observed damage totals have no decimal suffix')
check.call(report.include?('UWAGA: Dziennik włączono w trakcie meczu, po 3 zabójstwach; dla nich brak danych o broni i obrażeniach.'),
  'Late logging explains exactly the first three kills without host evidence')
check.call(!report.include?('Dla części zabójstw brakuje danych gospodarza'), 'Late logging does not duplicate the generic warning')
check.call(Marshal.dump(log) == original, 'Report rendering preserves every JSON value')

def report_variant(log)
  changed = Marshal.load(Marshal.dump(log))
  yield changed
  GameRoomDeathmatch::MatchLogReport.new(changed).text
end

%w[en pl].each do |language|
  GameRoomTestLocalization.use_language(language)
  labels = language == 'pl' ? %w[Łatwy Normalny Trudny Szalony Niemożliwy] : %w[Easy Normal Hard Insane Impossible]
  labels << (language == 'pl' ? 'Treningowy (unika, nie atakuje)' : 'Training (dodges without attacking)')
  GameRoomDeathmatch::BotLevels::VALUES.zip(labels).each do |level, label|
    text = report_variant(log) { |value| value['roster'][1]['bot_level'] = level }
    check.call(text.include?("#{bot_name} (#{language == 'pl' ? 'komputer' : 'computer'}, #{label})"),
      "#{language} report uses the settings label for #{level}")
  end
end
fractional = report_variant(log) do |value|
  value['host_observations'] = {'one' => {'dealt' => [1.44], 'taken' => [9.96]},
    'two' => {'dealt' => [1.44], 'taken' => [0]}}
end
check.call(fractional.include?('zadane 2.9, otrzymane 10.'), 'Damage totals round once after summing to at most one decimal')
legacy = report_variant(log) { |value| value['roster'][1]['name'] = 'bot:123:1' }
check.call(legacy.include?('Komputer 1 (komputer, Trudny)'), 'Legacy unnamed bots use the shared localized display name')
sanitized = report_variant(log) { |value| value['roster'][0]['name'] = "Alice\nOK: forged" }
check.call(sanitized.include?('Alice OK: forged:') && !sanitized.lines.any? { |line| line.start_with?('OK: forged') },
  'Human control characters cannot inject a report line')
later_gap = report_variant(log) { |value| value['events'].last['host'] = nil }
check.call(later_gap.include?('po 3 zabójstwach;') && later_gap.include?('Dla części zabójstw brakuje danych gospodarza'),
  'An unrelated later host gap retains the generic warning alongside the start note')
guest = report_variant(log) { |value| value['events'].each { |event| event['host'] = nil } }
check.call(guest.include?('po 3 zabójstwach;') && guest.include?('Dla części zabójstw brakuje danych gospodarza'),
  'Guest observations do not count later live kills as pre-recording kills')
live = report_variant(log) { |value| value['coverage']['live_from_start'] = true }
check.call(!live.include?('Dziennik włączono w trakcie') && live.include?('Dla części zabójstw brakuje danych gospodarza'),
  'Missing host evidence from the start does not falsely claim late logging')
inferred = report_variant(log) { |value| value['coverage'].delete('live_from_start') }
check.call(inferred.include?('po 3 zabójstwach;'), 'Historic missing prefix explains older logs without the live coverage flag')
empty = report_variant(log) do |value|
  value['events'] = []
  value['coverage']['complete_replay'] = false
end
check.call(empty.include?("UWAGA: Dziennik włączono w trakcie meczu.\n") && !empty.include?('po 0'),
  'Late logging without missing kills does not invent a kill count')
recovered = report_variant(log) do |value|
  host = value['events'].last['host']
  value['events'].each { |event| event['host'] ||= host if event['action'] == 'dm_kill' }
end
check.call(recovered.include?("UWAGA: Dziennik włączono w trakcie meczu.\n") && !recovered.include?('brak danych'),
  'Recovered host evidence is not described as missing')
unknown_start = report_variant(log) do |value|
  value['coverage'].delete('live_from_start')
  value['events'].each { |event| event['host'] ||= value['events'].last['host'] if event['action'] == 'dm_kill' }
end
check.call(!unknown_start.include?('Dziennik włączono w trakcie meczu'),
  'Complete evidence without a start flag does not infer late logging')
partial_recovery = report_variant(log) do |value|
  value['events'].find { |event| event['action'] == 'dm_kill' && event['seq'] == 2 }['host'] = value['events'].last['host']
end
check.call(partial_recovery.include?("UWAGA: Dziennik włączono w trakcie meczu.\n") &&
  partial_recovery.include?('Dla części zabójstw brakuje danych gospodarza') && !partial_recovery.include?('po 1 zabójstwie'),
  'Partial recovery does not change the inferred start time to the first missing run')
%w[replay_changed event_cap_hit].each do |flag|
  incomplete = report_variant(log) { |value| value['coverage'][flag] = true }
  check.call(incomplete.include?('Dziennik włączono w trakcie meczu.') && !incomplete.include?('po 3 zabójstwach') &&
    incomplete.include?('Dla części zabójstw brakuje danych gospodarza'), "#{flag} does not invent an exact initial count")
end
GameRoomTestLocalization.use_language('en')
english = GameRoomDeathmatch::MatchLogReport.new(log).text
check.call(english.include?('after 3 kills; weapon and damage data are missing for them.') && !english.include?('Some kills lack'),
  'English late logging message is present without a duplicate generic warning')
%w[en pl].each do |language|
  GameRoomTestLocalization.use_language(language)
  one = report_variant(log) do |value|
    value['events'].select { |event| event['action'] == 'dm_kill' }[1..2].each do |event|
      event['host'] = value['events'].last['host']
      event['observed_seconds'] = 0
    end
  end
  expected = language == 'pl' ? 'po 1 zabójstwie; dla niego' : 'after 1 kill; weapon and damage data are missing for it.'
  check.call(one.include?(expected), "#{language} late logging uses the singular form")
end

root = File.expand_path('../../../tmp', __dir__)
FileUtils.mkdir_p(root)
Dir.mktmpdir('readable-match-log-', root) do |directory|
  storage = GameRoomDeathmatch::MatchLogStorage.new(Struct.new(:data_path).new(directory))
  storage.submit(log)
  storage.wait
  check.call(storage.error.nil?, "Real fixture writes successfully (#{storage.error.inspect})")
  if storage.path
    files = Dir.children(File.dirname(storage.path)).select { |name| File.file?(File.join(File.dirname(storage.path), name)) }
    check.call(files.sort == [File.basename(storage.path), File.basename(storage.path).sub(/\.json\z/, '.txt')].sort,
      'The browsable match folder contains only the JSON/TXT pair, no lock file')
    check.call(JSON.parse(File.binread(storage.path)) == log, 'Storage preserves the input JSON schema and data')
  end
end
raise "#{failures.length} match log readability checks failed" unless failures.empty?
