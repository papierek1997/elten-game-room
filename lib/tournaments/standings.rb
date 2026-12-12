# encoding: UTF-8
require_relative 'publication'

module GameRoomTournaments
  # Game-neutral arithmetic. Callers supply verified results of one tournament.
  class Standings
    Data = Publication::Data
    MATCH_POINTS = {'win' => 2, 'draw' => 1, 'loss' => 0}.freeze
    # A current phase has at most 256 results. Win-series history spans several
    # phases, but must retain the same identity, shape and aggregate byte budget.
    def self.validated_results(units:, results:, max_results: 256)
      unless units.is_a?(Array) && units.size.between?(2, 256) && units.uniq.size == units.size &&
          max_results.is_a?(Integer) && max_results.between?(1, 4096) &&
          results.is_a?(Array) && results.size <= max_results
        raise Publication::Invalid, :invalid_standings
      end
      units.each { |id| Data.text!(id, bytes: 256) }
      rows = Data.copy(results, max_bytes: 262_144, max_nodes: 16_384, max_depth: 8)
      ids = []
      rows.each do |result|
        unless result.is_a?(Hash) && (result.keys - %w[id participants winners scores score_order places forfeits resolution]).empty? &&
            (!result.key?('score_order') || %w[higher lower].include?(result['score_order']))
          raise Publication::Invalid, :invalid_standings
        end
        Data.text!(result['id'], bytes: 256)
        people, winners, scores = result.values_at('participants', 'winners', 'scores')
        unless !ids.include?(result['id']) && people.is_a?(Array) && people.size >= 2 && people.uniq == people &&
            (people - units).empty? && winners.is_a?(Array) && winners.uniq == winners && (winners - people).empty? &&
            (scores.nil? || (scores.is_a?(Hash) && scores.keys.sort == people.sort &&
              scores.values.all? { |score| score.is_a?(Integer) || (score.is_a?(Float) && score.finite?) }))
          raise Publication::Invalid, :invalid_standings
        end
        if result.key?('places')
          places=result['places']
          unless places.is_a?(Array) && !places.empty? && places.all? { |group| group.is_a?(Array) && !group.empty? && group.all? { |unit| people.include?(unit) } } &&
              places.flatten.size==people.size && places.flatten.sort==people.sort &&
              (places.first==winners || winners.empty? && result['resolution']=='administrative' && places.first.sort==people.sort)
            raise Publication::Invalid, :invalid_standings
          end
        end
        if result.key?('resolution')
          unless %w[all_zero administrative].include?(result['resolution']) &&
              (result['resolution'] != 'all_zero' || winners.empty? && scores.nil? && !result.key?('places') && !result.key?('forfeits'))
            raise Publication::Invalid, :invalid_standings
          end
        end
        if result.key?('forfeits')
          forfeits = result['forfeits']
          unless forfeits.is_a?(Array) && forfeits.uniq == forfeits && (forfeits - people).empty? &&
              (forfeits & winners).empty? && result.key?('places')
            raise Publication::Invalid, :invalid_standings
          end
        end
        ids << result['id']
      end
      orders = rows.select { |result| result['scores'] }.map { |result| result.fetch('score_order', 'higher') }.uniq
      raise Publication::Invalid, :invalid_standings if orders.size > 1
      rows
    end

    def self.calculate(units:, results:, points: nil, max_results: 256)
      if points
        unless points.is_a?(Hash) && points.keys.sort == %w[draw loss win] &&
            points.values.all? { |value| value.is_a?(Integer) && value.between?(0, 1_000_000) ||
              value.is_a?(Float) && value.finite? && value.between?(0, 1_000_000) }
          raise Publication::Invalid, :invalid_points_policy
        end
        points = Data.freeze_tree(Data.copy(points))
      end
      rows = validated_results(units: units, results: results, max_results: max_results)
      orders = rows.select { |result| result['scores'] }.map { |result| result.fetch('score_order', 'higher') }.uniq
      explicit_order = rows.any? { |result| result.key?('score_order') } && orders.first
      table = units.sort.map do |unit|
        own = rows.select { |result| result['participants'].include?(unit) }
        scored = own.select { |result| result['scores'] }
        sporting = own.reject { |r| r['resolution'] == 'all_zero' }
        {'unit' => unit, 'played' => own.size, 'wins' => sporting.count { |r| r['winners'].include?(unit) },
          'losses' => sporting.count { |r| !r['winners'].empty? && !r['winners'].include?(unit) },
          'draws' => sporting.count { |r| r['winners'].empty? }, 'scored_matches' => scored.size,
          'score_for' => scored.empty? ? nil : scored.sum { |r| r['scores'].fetch(unit) },
          'score_against' => scored.empty? ? nil : scored.sum { |r| r['scores'].reject { |id, _| id == unit }.values.sum }}
      end
      if points
        table.each do |row|
          unit=row['unit']
          row['points'] = rows.select{|result|result['participants'].include?(unit)}.sum do |result|
            next 0 if result['resolution'] == 'all_zero' || result.fetch('forfeits', []).include?(unit)
            (result['participants']-[unit]).sum{|opponent|points.fetch(comparison(result,unit,opponent))}
          end
        end
      end
      table.each { |row| row['score_order'] = explicit_order } if explicit_order
      Data.freeze_tree(Data.copy(table, max_bytes: 262_144, max_nodes: 16_384, max_depth: 8))
    end

    # Administrative zero awards count as played, but have no sporting score.
    # A missing numeric score for a real win/loss/draw must still break a tie
    # by other criteria, never be treated as zero.
    def self.complete_scores?(row)
      sporting = row.fetch('wins') + row.fetch('losses') + row.fetch('draws')
      sporting.positive? && row.fetch('scored_matches') == sporting
    end

    def self.comparison(result,unit,opponent)
      if result.key?('places')
        own=result['places'].index { |group| group.include?(unit) }
        other=result['places'].index { |group| group.include?(opponent) }
        return own==other ? 'draw' : own<other ? 'win' : 'loss'
      end
      winners=result['winners']
      return 'draw' if winners.empty?
      own_win,other_win=winners.include?(unit),winners.include?(opponent)
      # The game's winner is authoritative, even when small points measure
      # rallies rather than sets. Co-winners share a place.
      return 'draw' if own_win && other_win
      return 'win' if own_win
      return 'loss' if other_win
      scores=result['scores']
      return 'draw' unless scores
      order=scores.fetch(unit)<=>scores.fetch(opponent)
      order=-order if result.fetch('score_order','higher')=='lower'
      order.zero? ? 'draw' : order.positive? ? 'win' : 'loss'
    end
    private_class_method :comparison
  end
end
