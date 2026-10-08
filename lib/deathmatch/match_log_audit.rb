module GameRoomDeathmatch
  class MatchLogAudit
    attr_reader :findings, :kills, :deaths, :total_kills

    def initialize(log)
      @log, @findings = log, []
      @kills, @deaths, @round_scores = Array.new(8, 0), Array.new(8, 0), Array.new(8, 0)
      @lives, @active = Array.new(8, 3), Array.new(8, false)
      log.fetch('initial_roster', log.fetch('roster', [])).each { |row| @active[row.fetch('seat')] = true }
      @round, @phase, @sequence, @total_kills = 1, 'playing', 0, 0
      @lms = log.fetch('header').fetch('mode') == 'lms'
      log.fetch('events').each { |event| apply(event) }
      compare_final if log.fetch('coverage', {})['complete_replay'] && !log.dig('coverage', 'event_cap_hit')
    end

    private

    def problem(code, seat: '-', seq: @sequence)
      @findings << {'code' => code, 'seat' => seat, 'seq' => seq}
    end

    def apply(event)
      case event['action']
      when 'dm_kill' then kill(event)
      when 'dm_join', 'dm_leave', 'dm_score_reset' then reset_seat(event)
      when 'dm_round_start', 'dm_round_end' then round(event) if @lms
      end
    end

    def kill(event)
      seq, killer, victim = event.values_at('seq', 'killer', 'victim')
      problem('sequence', seq: seq) unless seq == @sequence + 1
      @sequence = seq
      return problem('seat', seat: "#{killer},#{victim}", seq: seq) unless [killer, victim].all? { |seat| seat.is_a?(Integer) && seat.between?(0, 7) }
      problem('self_kill', seat: killer) if killer == victim
      @kills[killer] += 1
      @deaths[victim] += 1
      @total_kills += 1
      extra = event['host']
      if extra
        problem('dead_victim', seat: victim) if extra['victim_health_before'].to_f <= 0
        problem('dead_killer', seat: killer) if extra['killer_health'].to_f <= 0
      end
      return unless @lms
      problem('eliminated', seat: victim) if @lives[victim] <= 0
      problem('eliminated', seat: killer) if @lives[killer] <= 0
      problem('round_phase', seat: victim) unless @phase == 'playing'
      @lives[victim] -= 1
    end

    def reset_seat(event)
      seat = event['seat']
      return problem('seat', seat: seat) unless seat.is_a?(Integer) && seat.between?(0, 7)
      @kills[seat] = @deaths[seat] = @round_scores[seat] = 0
      @lives[seat] = 0 if @lms
      @active[seat] = true if event['action'] == 'dm_join'
      @active[seat] = false if event['action'] == 'dm_leave'
    end

    def round(event)
      if event['action'] == 'dm_round_start'
        problem('round_count') unless event['round'] == @round + 1 && @phase == 'intermission'
        @round = event['round']
        @phase = 'playing'
        @lives = @active.map { |active| active ? 3 : 0 }
      else
        survivors = @active.each_index.select { |seat| @active[seat] && @lives[seat] > 0 }
        problem('round_count') unless event['round'] == @round && @phase == 'playing' && survivors.length <= 1
        @phase = 'intermission'
        @round_scores[survivors.first] += 1 if survivors.length == 1
      end
    end

    def compare_final
      final = @log.fetch('final')
      problem('sequence') if final.key?('kill_sequence') && final['kill_sequence'] != @sequence
      final.fetch('scores').each_with_index { |value, seat| problem('score', seat: seat) unless value == @kills[seat] }
      final.fetch('deaths').each_with_index { |value, seat| problem('deaths', seat: seat) unless value == @deaths[seat] }
      problem('total_deaths') unless final.fetch('deaths').sum == @deaths.sum
      return unless @lms
      final.fetch('lives').each_with_index do |value, seat|
        problem('negative_lives', seat: seat) if value < 0
        problem('lives', seat: seat) unless value == @lives[seat]
      end
      final.fetch('round_scores').each_with_index { |value, seat| problem('round_score', seat: seat) unless value == @round_scores[seat] }
      problem('round_count') unless final['round'] == @round
    end
  end
end
