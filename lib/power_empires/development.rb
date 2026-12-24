# frozen_string_literal: true

require_relative 'tech_tree'

module GameRoomPowerEmpires
  # [researcher, gold, timber, ticks]. A technology belongs to its seat and
  # is paid once. Lost laboratories lose unfinished research, not known skills.
  module Development
    TECH=%i[forge mill stables tower temple crypt shipyard workshop].flat_map do |lab|
      TechTree.for.list(lab,'can_research').map do |k|
        cost,ticks=TechTree.price_and_time(k)
        [k,[lab,cost[0].to_i,cost[1].to_i,ticks].freeze]
      end
    end.to_h.freeze
    ABILITY={recall: :a_recall, storm: :a_meteors, summon_dragon: :a_summon_dragon, blight: :a_deadly_fog,
      raise_dead: :a_raise_dead, vision: :a_holy_vision, conversion: :a_conversion,
      resurrection: :a_resurrection, exorcism: :a_exorcism, magic_protection: :a_magic_protection}.freeze
    # Passive healing and its research are not castable orders. Only accept
    # abilities provided by the caster, at the price in the authored rules.
    tree=TechTree.for
    SELF_SPELLS=ABILITY.filter_map { |spell,ability| spell unless tree.property(ability,'effect_target')=='ask' }.freeze
    MAGIC=ABILITY.to_h do |spell,ability|
      caster=%i[priest mage necromancer].find { |kind| tree.list(kind,'can_use').include?(ability) }
      [spell,[caster,tree.list(ability,'requirements').first,tree.property(ability,'mana_cost').to_i,1].freeze]
    end.freeze

  end
end
