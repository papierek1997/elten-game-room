require_relative 'group_qualification'
require_relative 'compact_group_seeding'
require_relative 'league_plan'
require_relative 'coordination_request'
require 'digest'
require 'json'

module GameRoomTournaments
  # Additional real games decide sporting order without adding points to the
  # original group table. Every snapshot is carried by its reviewed lineage.
  module GroupTiebreak
    MATCH_LIMIT = 256
    HISTORY_FIELDS = %w[id winners scores score_order places forfeits resolution].freeze
    module_function
    def snapshot(summary:, candidate:, record: nil)
      copy_snapshot({'policy' => candidate['group_advancement'], 'groups' => summary.fetch('groups'),
        'results_by_group' => summary.fetch('group_results'), 'wildcard_order' => {},
        'membership' => candidate['membership'], 'roster' => record && record.dig('evidence','source','roster')})
    end
    def projection(snapshot)
      snapshot_shape!(snapshot)
      groups = snapshot.fetch('groups')
      state = if groups.any? { |g| g['qualification']['state'] == 'tie_requires_resolution' }
        'tie_requires_resolution'
      else
        'awaiting_seeding'
      end
      cross = nil
      if state == 'awaiting_seeding'
        cross = snapshot['policy'] == GroupAdvancement::COMPACT ?
          CompactGroupSeeding.build(groups: groups, results_by_group: snapshot['results_by_group'], wildcard_order: snapshot['wildcard_order']) :
          CrossGroupSeeding.build(groups: groups)
        state = cross['state'] == 'ready' ? 'ready_knockout' : 'seeding_tie_requires_resolution'
      end
      {'group_state' => state, 'groups' => groups, 'group_results' => snapshot['results_by_group'], 'cross_seeding' => cross,
        'qualified' => cross && cross['state'] == 'ready' ? cross['seeds'] : groups.flat_map { |g| g['qualification']['qualified'] }}
    end
    def tasks(snapshot)
      snapshot_shape!(snapshot)
      groups = snapshot['groups']
      total = groups.sum { |g| g['units'].size }
      target = GroupAdvancement.target(total, policy: snapshot['policy'])
      extra = target % groups.size
      minimum = groups.select { |g| g['units'].size > g['places'] }.map { |g| g['units'].size }.min
      tasks = groups.flat_map do |group|
        table = group['qualification']['standings']
        table.group_by { |row| row['place'] }.filter_map do |place, tied|
          relevant = place <= group['places'] || (extra.positive? &&
            (place <= group['places'] + 1 || (group['units'].size > minimum && place == table.last['place'])))
          next unless tied.size > 1 && relevant
          {'group' => group['id'], 'place' => place, 'units' => tied.map { |row| row['unit'] }.sort}
        end
      end
      return tasks unless tasks.empty?
      view = projection(snapshot)
      unresolved = view.dig('cross_seeding', 'unresolved') || []
      unresolved.size > 1 ? [{'group' => nil, 'place' => 0, 'units' => unresolved.sort}] : []
    end
    def build(snapshot:, attempt:)
      raise Publication::Invalid, :invalid_knockout_configuration unless Publication::Data.integer?(attempt,1) && attempt <= 255
      pending = tasks(snapshot)
      raise Publication::Invalid, :invalid_phase_results if pending.empty?
      qualification = {'snapshot' => snapshot, 'tasks' => pending, 'attempt' => attempt}
      generation = Digest::SHA256.hexdigest(JSON.generate(['group-tiebreak-v1', qualification]))
      matches = pending.flat_map { |task| pairings(task['units']) }
      matches = wildcard_part(matches, pending, snapshot, attempt)
      matches.each_with_index { |match,index| match['id'] = "#{generation}:#{index+1}" }
      seeds = pending.flat_map { |task| task['units'] }.uniq.sort
      Publication::Data.freeze_tree(Publication::Data.copy({'generation' => generation, 'round' => attempt,
        'seeds' => seeds, 'players_per_match' => 2, 'byes' => [], 'matches' => matches,
        'dispatch_allowed' => false, 'qualification' => qualification}, max_bytes: 1_048_576, max_nodes: 65_536, max_depth: 16))
    end
    def pairings(units)
      LeaguePlan.build(participants: units, players_per_match: 2, pairing: 'all_combinations', rematch: false)
        .map { |match| {'id' => '', 'participants' => match['players']} }
    end
    private_class_method :pairings

    # A tie between third-place finishers in 24 to 31 compact groups
    # can require 276..465 games. Split only this previously unplayable
    # league, never the sporting tie. Both halves keep the same contenders.
    def wildcard_part(matches, pending, snapshot, attempt)
      if matches.size <= MATCH_LIMIT
        raise Publication::Invalid, :invalid_phase_results if snapshot.key?('wildcard_history')
        return matches
      end
      unless pending.one? && pending.first['group'].nil? && matches.size <= MATCH_LIMIT * 2
        raise Publication::Invalid, :plan_too_large
      end
      later = snapshot.key?('wildcard_history')
      if later
        original = snapshot.reject { |key, _| key == 'wildcard_history' }
        first = build(snapshot: original, attempt: attempt - 1)
        history = unpack(snapshot['wildcard_history'], first['matches'])
        Standings.validated_results(units: first['seeds'], results: history)
        unless history.map { |r| r['id'] } == first['matches'].map { |m| m['id'] }
          raise Publication::Invalid, :invalid_phase_results
        end
      end
      matches.each_with_index.filter_map { |match, i| match if i.odd? == later }
    end
    private_class_method :wildcard_part

    def from_metadata(metadata)
      proof = metadata.fetch('qualification')
      CoordinationRequest.fields!(proof, %w[snapshot tasks attempt])
      plan = build(snapshot: proof['snapshot'], attempt: proof['attempt'])
      raise Publication::Invalid, :phase_changed unless plan['qualification'] == proof &&
        plan.slice('round','seeds','players_per_match','generation') == metadata.slice('round','seeds','players_per_match','generation')
      plan
    end
    # Keep the original result IDs. Recover the players from the verified
    # schedule instead of repeating both names in hundreds of rows.
    def unpack(history, fixtures)
      unless history.is_a?(Array) && history.size == fixtures.size && history.size.between?(1, MATCH_LIMIT)
        raise Publication::Invalid, :invalid_phase_results
      end
      history.each_with_index.map do |values, index|
        unless values.is_a?(Array) && values.size == HISTORY_FIELDS.size
          raise Publication::Invalid, :invalid_phase_results
        end
        HISTORY_FIELDS.zip(values).to_h.compact.merge('participants' => fixtures[index]['participants'])
      end
    end
    private_class_method :unpack

    def standings(units, results, history = nil)
      if history
        first = pairings(units.sort).each_slice(2).map(&:first)
        results = unpack(history, first) + results
      end
      StandingsRanking.calculate(units: units, results: results,
        points: Standings::MATCH_POINTS, criteria: StandingsRanking::CRITERIA,
        max_results: history ? 2 * MATCH_LIMIT : MATCH_LIMIT)
    end
    def progress(plan:, results:)
      snapshot = copy_snapshot(plan['qualification']['snapshot'])
      index = plan['matches'].to_h { |m| [m['id'], m['participants']] }
      Standings.calculate(units: plan['seeds'], results: results)
      raise Publication::Invalid, :invalid_phase_results unless results.all? { |r| index[r['id']] == r['participants'] }
      return {'state' => 'awaiting_results', 'snapshot' => snapshot} unless results.size == index.size
      tasks = plan['qualification']['tasks']
      history = snapshot.delete('wildcard_history')
      if !history && tasks.one? && !tasks.first['group'] && index.size < plan['seeds'].size * (plan['seeds'].size - 1) / 2
        by_id = results.to_h { |row| [row['id'], row] }
        # Match order and object key order must agree with the stored phase.
        snapshot['wildcard_history'] = copy_snapshot(index.keys.map { |id| by_id.fetch(id).values_at(*HISTORY_FIELDS) })
        snapshot = snapshot.sort.to_h
        return {'state' => 'seeding_tie_requires_resolution', 'snapshot' => snapshot}
      end
      tasks.each do |task|
        own = results.select { |r| (r['participants'] - task['units']).empty? }
        ranked = standings(task['units'], own, history)
        order = ranked.to_h { |row| [row['unit'], row['place']] }
        if task['group']
          group = snapshot['groups'].find { |g| g['id'] == task['group'] }
          table = group['qualification']['standings'].map do |row|
            order.key?(row['unit']) ? row.merge('place' => task['place'] + order[row['unit']] - 1) : row
          end.sort_by { |row| [row['place'], row['unit']] }
          group['qualification'] = GroupQualification.from_table(table: table, places: group['places'])
        else
          # A replay only ranks the entrants who are still tied. Keep their
          # existing band, including when a second or third replay is needed.
          wildcards = snapshot['wildcard_order']
          base = wildcards.fetch(task['units'].first, 1)
          wildcards.merge!(order.transform_values { |place| base + place - 1 })
          snapshot['wildcard_order'] = wildcards.sort.to_h
        end
      end
      view = projection(snapshot)
      {'state' => view['group_state'], 'snapshot' => snapshot, 'projection' => view}
    end

    # Validate containers before arithmetic/indexing. Do not rebuild standings:
    # an earlier tiebreak may have changed places without changing group points.
    def snapshot_shape!(snapshot)
      unless snapshot.is_a?(Hash) && snapshot['groups'].is_a?(Array) && !snapshot['groups'].empty? &&
          snapshot['results_by_group'].is_a?(Array) && snapshot['results_by_group'].size == snapshot['groups'].size &&
          snapshot['results_by_group'].all? { |rows| rows.is_a?(Array) &&
            rows.all? { |row| row.is_a?(Hash) && row['participants'].is_a?(Array) } } &&
          snapshot['wildcard_order'].is_a?(Hash) &&
          snapshot['wildcard_order'].values.all? { |place| Publication::Data.integer?(place, 1) }
        raise Publication::Invalid, :invalid_group_plan
      end
      snapshot['groups'].each do |group|
        unless group.is_a?(Hash) && group['units'].is_a?(Array) && !group['units'].empty? &&
            group['places'].is_a?(Integer) && group['places'].between?(1, group['units'].size) &&
            group['qualification'].is_a?(Hash)
          raise Publication::Invalid, :invalid_group_plan
        end
        qualification = group['qualification']
        unless qualification['qualified'].is_a?(Array) && qualification['standings'].is_a?(Array) &&
            !qualification['standings'].empty? && qualification['standings'].all? { |row|
              row.is_a?(Hash) && row['unit'].is_a?(String) &&
                row['place'].is_a?(Integer) && row['place'].between?(1, group['units'].size)
            }
          raise Publication::Invalid, :invalid_group_plan
        end
      end
    end
    private_class_method :snapshot_shape!

    # A qualified snapshot retains the whole original group table. Reading or
    # replaying it must use the same bounded shape as its initial construction.
    def copy_snapshot(value)
      Publication::Data.copy(value, max_bytes: 1_048_576, max_nodes: 65_536, max_depth: 16)
    end
    private_class_method :copy_snapshot
  end
end
