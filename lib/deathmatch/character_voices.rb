require_relative 'professions'

module GameRoomDeathmatch
  module CharacterVoices
    BY_PROFESSION = {
      'soldier' => %w[player ai2 radio4 radio5],
      'berserker' => %w[ai4 ai1],
      'partisan' => %w[ai3 ai7],
      'mercenary' => %w[ai5 ai6]
    }.transform_values { |ids| ids.each(&:freeze).freeze }.freeze
    DATA = BY_PROFESSION.values.flatten.to_h do |id|
      pain = (1..3).map { |n| id == 'player' && n == 1 ? 'deathmatch_hit' : "rtr_voice_#{id}_pain#{n}" }
      death = (1..2).map { |n| id == 'player' && n == 1 ? 'deathmatch_death' : "rtr_voice_#{id}_death#{n}" }
      [id, {pain: pain.freeze, death: death.freeze}.freeze]
    end.freeze
    ASSETS = DATA.values.flat_map { |value| value.values.flatten }.freeze

    module_function

    def default(profession)
      BY_PROFESSION.fetch(profession || 'soldier').first
    end

    def valid?(profession, id)
      BY_PROFESSION.fetch(profession || 'soldier', []).include?(id)
    end

    def normalize(values)
      source = values.is_a?(Hash) ? values : {}
      BY_PROFESSION.to_h { |profession, ids| [profession, ids.find { |id| id == source[profession] } || ids.first] }
    end

    def asset(profession, id, kind, number)
      family = case kind
      when 'hit', 'arrow_damage' then :pain
      when 'death' then :death
      end
      return unless family
      clips = DATA.fetch(valid?(profession, id) ? id : default(profession)).fetch(family)
      clips[number % clips.length]
    end

    def assign(professions, bots, choices, seed:)
      random = Random.new(seed)
      result = professions.each_with_index.map do |profession, seat|
        next if bots[seat]
        valid?(profession, choices[seat]) ? choices[seat] : default(profession)
      end
      professions.each_with_index do |profession, seat|
        next unless bots[seat]
        counts = BY_PROFESSION.fetch(profession || 'soldier').to_h { |id| [id, result.count(id)] }
        available = counts.select { |_, count| count == counts.values.min }.keys
        result[seat] = available[random.rand(available.length)]
      end
      result
    end
  end
end
