require_relative 'match_log_audit'
require_relative 'bot_levels'
require_relative '../game_content'
require_relative '../game_room_localization'

module GameRoomDeathmatch
  class MatchLogReport
    using GameRoomLocalization::Translations

    def initialize(log)
      @log = log
      @audit = MatchLogAudit.new(log)
    end

    def _(text); GameRoomContent.utf8(super(text)); end

    def text
      lines = [_('OK: Match log (beta), match %{match}.') % {match: @log.dig('header', 'match_id')}]
      lines.concat(summaries)
      @audit.findings.each do |finding|
        lines << _('PROBLEM: %{check}; seat %{seat}; kill sequence %{seq}.') % {
          check: checks.fetch(finding['code']), seat: display_seat(finding['seat']), seq: finding['seq']}
      end
      lines << _('OK: No inconsistencies in the available data.') if @audit.findings.empty?
      lines.concat(coverage_warnings)
      lines.concat(suspicion_warnings)
      lines.join("\n") + "\n"
    end

    private

    def display_seat(value)
      value.to_s.split(',').map { |seat| seat.match?(/\A-?\d+\z/) ? seat.to_i + 1 : seat }.join(',')
    end

    def display_participant(row)
      name = row.fetch('name')
      text = GameRoomContent.utf8(GameRoomParticipants.display_name(name))
      if GameRoomParticipants.bot?(name)
        level = BotLevels.labels[row['bot_level']]
        details = [_('computer'), level && GameRoomContent.utf8(level)].compact.join(', ')
        text = "#{text} (#{details})"
      end
      text.gsub(/[[:cntrl:]]/, ' ')
    end

    def damage_total(observations, key, seat)
      total = observations.sum { |data| data[key][seat].to_f }.round(1)
      total == total.to_i ? total.to_i : total
    end

    def checks
      {'sequence' => _('Kill sequence gap, duplicate or reversal'), 'seat' => _('Invalid seat'),
        'self_kill' => _('Killer and victim are the same'), 'dead_victim' => _('Victim was already dead'),
        'dead_killer' => _('Killer was dead (including delayed damage)'), 'eliminated' => _('Kill after LMS elimination'),
        'round_phase' => _('Kill outside an active round'), 'round_count' => _('Inconsistent round number or transition'),
        'score' => _('Final kills differ from events since the last seat reset'),
        'deaths' => _('Final deaths differ from events since the last seat reset'),
        'total_deaths' => _('Total deaths differ from kill events after accounting for seat resets'),
        'negative_lives' => _('Negative LMS lives'), 'lives' => _('LMS lives differ from events'),
        'round_score' => _('Rounds won differ from round events')}
    end

    def summaries
      @log.fetch('roster').map do |row|
        seat = row.fetch('seat')
        text = _('OK: Seat %{seat}, %{name}: kills %{kills}, deaths %{deaths}.') % {seat: display_seat(seat),
          name: display_participant(row),
          kills: @log.dig('final', 'scores', seat), deaths: @log.dig('final', 'deaths', seat)}
        observations = @log.fetch('host_observations', {}).values
        unless observations.empty?
          text += ' ' + _('Observed damage dealt %{dealt}, taken %{taken}.') % {
            dealt: damage_total(observations, 'dealt', seat),
            taken: damage_total(observations, 'taken', seat)}
        end
        text
      end
    end

    def coverage_warnings
      lines = []
      coverage = @log.fetch('coverage', {})
      if !coverage['complete_replay'] || coverage['event_cap_hit']
        lines << _('WARNING: Incomplete event history; final counters cannot be fully checked.')
      end
      if coverage['replay_changed']
        lines << _('WARNING: Accepted history changed; the file contains the latest accepted prefix.')
      end
      lines.concat(host_coverage_warnings)
      if @log['events'].any? { |event| %w[dm_join dm_leave dm_bot dm_score_reset].include?(event['action']) }
        lines << _('WARNING: Damage totals belong to seats and may include previous occupants.')
      end
      lines << _('WARNING: Older host observation periods were truncated.') if coverage['host_observation_cap_hit']
      lines << _('WARNING: Damage covers only locally observed host periods; historic kill times may be unknown.')
      lines
    end

    def host_coverage_warnings
      kills = @log.fetch('events').select { |event| event['action'] == 'dm_kill' }
      prefix = kills.take_while { |event| event['observed_seconds'].nil? }
      coverage = @log.fetch('coverage', {})
      live = coverage['live_from_start']
      late = live == false || live.nil? && prefix.any? { |event| !event['host'] }
      exact = coverage['complete_replay'] && !coverage['replay_changed'] && !coverage['event_cap_hit']
      missing = late && exact && prefix.none? { |event| event['host'] } ? prefix.length : 0
      lines = []
      if missing > 0
        lines << GameRoomContent.utf8(n_(
          'WARNING: Logging started during the match, after %{kills} kill; weapon and damage data are missing for it.',
          'WARNING: Logging started during the match, after %{kills} kills; weapon and damage data are missing for them.', missing)) % {kills: missing}
      elsif late
        lines << _('WARNING: Logging started during the match.')
      end
      if kills.drop(missing).any? { |event| !event['host'] }
        lines << _('WARNING: Some kills lack host health, weapon and damage evidence.')
      end
      lines
    end

    def suspicion_warnings
      confirmed = @log.dig('header', 'match_duration_seconds')
      duration = (confirmed || @log.dig('header', 'duration_seconds')).to_f
      return [] unless duration >= 600 && (confirmed || @log.dig('coverage', 'live_from_start'))
      @log.fetch('final').fetch('scores').each_with_index.flat_map do |kills, seat|
        lines = []
        if kills >= 100 && @log.dig('final', 'deaths', seat) == 0
          lines << _('WARNING: Seat %{seat}: at least 100 kills without a death over at least 10 minutes; not proof of an error.') % {seat: display_seat(seat)}
        end
        if kills / (duration / 60) > 30
          lines << _('WARNING: Seat %{seat}: more than 30 kills per minute over at least 10 minutes; not proof of an error.') % {seat: display_seat(seat)}
        end
        lines
      end
    end
  end
end
