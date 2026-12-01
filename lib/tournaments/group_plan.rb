require_relative 'league_plan'
require_relative 'group_qualification'
require_relative 'group_advancement'

module GameRoomTournaments
  # Local candidate only. The caller explicitly supplies the roster order;
  # distribution neither invents seeding nor changes an accepted roster.
  class GroupPlan
    def self.layout(participant_count:, group_count:, places_per_group:, players_per_match:, advancement: nil)
      if GroupAdvancement.automatic?(advancement)
        group_count = GroupAdvancement.group_count(participant_count, policy: advancement)
      end
      unless participant_count.is_a?(Integer) && participant_count.between?(4, 256) &&
          group_count.is_a?(Integer) && group_count.between?(2, 128) &&
          players_per_match.is_a?(Integer) && players_per_match.between?(2, 8) &&
          participant_count / group_count >= players_per_match &&
          (GroupAdvancement.automatic?(advancement) ||
            (advancement.nil? && places_per_group.is_a?(Integer) && places_per_group.between?(1, participant_count / group_count)))
        raise LeaguePlan::Invalid, :invalid_group_configuration
      end
      base, extra = participant_count.divmod(group_count)
      sizes = Array.new(group_count) { |i| i < extra ? base + 1 : base }
      [sizes, GroupAdvancement.places(group_sizes: sizes, policy: advancement, explicit: places_per_group)]
    rescue Publication::Invalid => error
      raise LeaguePlan::Invalid, error.code
    end
    private_class_method :layout

    def self.count_for_sizes(sizes, players_per_match:, pairing:, rematch:, limit:)
      total = sizes.tally.sum do |size, groups|
        matches = LeaguePlan.match_count(participant_count: size, players_per_match: players_per_match, pairing: pairing, rematch: rematch)
        raise LeaguePlan::Invalid, :too_many_group_matches if matches > 256
        matches * groups
      end
      raise LeaguePlan::Invalid, :too_many_matches if total > limit
      total
    end
    private_class_method :count_for_sizes

    def self.match_count(participant_count:, players_per_match:, pairing:, rematch:, limit: 5000, **shape)
      sizes, = layout(participant_count: participant_count, players_per_match: players_per_match, **shape)
      count_for_sizes(sizes, players_per_match: players_per_match, pairing: pairing, rematch: rematch, limit: limit)
    end

    def self.build(participants:, group_count:, places_per_group:, players_per_match:, pairing:, rematch:, advancement: nil)
      sizes, places = layout(participant_count: participants.is_a?(Array) ? participants.size : nil,
        group_count: group_count, places_per_group: places_per_group, players_per_match: players_per_match, advancement: advancement)
      # Validate across groups too: the league planner alone would not see a
      # duplicated account in two different groups. No large global fixture set.
      unless participants.all? { |name| name.is_a?(String) }
        raise LeaguePlan::Invalid, :invalid_participants
      end
      total = count_for_sizes(sizes, players_per_match: players_per_match, pairing: pairing, rematch: rematch, limit: 5000)
      groups = sizes.map { [] }
      participants.each_with_index { |unit, index| groups[index % groups.size] << unit }
      plans = groups.map.with_index do |units, index|
        fixtures = LeaguePlan.build(participants: units, players_per_match: players_per_match,
          pairing: pairing, rematch: rematch)
        group_id = "group-#{index + 1}"
        {'id' => group_id, 'units' => units, 'places' => places[index],
          'matches' => fixtures.map { |match| {
            'id' => "#{group_id}-match-#{match['number']}", 'participants' => match['players'], 'leg' => match['leg']
          } }}
      end
      # LeaguePlan has now validated encoding and name syntax before downcase.
      unless participants.map(&:downcase).uniq.size == participants.size
        raise LeaguePlan::Invalid, :invalid_participants
      end
      Publication::Data.freeze_tree(Publication::Data.copy({
        'state' => 'local_candidate', 'dispatch_allowed' => false,
        'distribution' => 'cyclic_roster_order', 'groups' => plans,
        'match_count' => total, 'qualification_places' => places.sum
      }, max_bytes: 4_194_304, max_nodes: 131_072, max_depth: 10))
    end
  end
end
