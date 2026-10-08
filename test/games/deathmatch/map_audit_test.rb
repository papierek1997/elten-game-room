require_relative '../../support/deathmatch_map_audit'

rows, failures = [], []
GameRoomDeathmatch::Maps.all.each do |map|
  begin
    row = DeathmatchMapAudit.geometry(map)
    raise 'invalid, overlapping or disconnected spawns' unless row[:valid_spawns] && !row[:spawn_on_door]
    raise 'inaccessible loot candidates' unless row[:unreachable_loot_cells].empty?
    raise 'door does not open and close' unless row[:doors].all? { |door| door[:cycle] }
    row[:smoke] = [2, 8].map { |count| DeathmatchMapAudit.smoke(map, count) }
    rows << row
    puts "PASS #{map.id}: components=#{row[:components]}, loot outside=#{row[:unreachable_loot_cells].length}, frames=#{row[:smoke].map { |run| run[:max_frame_ms].round(2) }} ms"
  rescue StandardError => error
    failures << [map.id, error.message, error.backtrace.first(4)]
    warn "FAIL #{map.id}: #{error.message}"
  end
end
if ENV['DEATHMATCH_MAP_AUDIT']
  File.write(ENV.fetch('DEATHMATCH_MAP_AUDIT'), JSON.pretty_generate({maps: rows, failures: failures}))
end
raise failures.inspect unless failures.empty?
puts "Deathmatch map audit: #{rows.length} maps, #{rows.sum { |row| row[:smoke].length }} bounded bot matches"
