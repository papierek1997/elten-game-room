# frozen_string_literal: true

module GameRoomPowerEmpires
  module MagicRules
    KEEPERS=%i[mage priest].freeze
    PROTECTION=[0,25,45,57,65].freeze
    module_function

    def recall_limit(width,from,to)
      dx=from%width-to%width; dy=from/width-to/width
      squared=dx*dx+dy*dy
      distance=Integer.sqrt(squared)
      distance+=1 if distance*distance<squared
      [12,72/([distance,1].max+1)].max
    end

    def passenger_volume(carrier,passenger)
      carrier==:rune_circle ? 1 : World::VOLUME.fetch(passenger)
    end

    def accepts?(carrier,passenger)
      carrier!=:rune_circle || KEEPERS.include?(passenger)
    end

    def augment(attrs)
      attrs[:magic_protection]={
        'class'=>%w[upgrade], 'cost'=>%w[50 0], 'time_cost'=>%w[120],
        'requirements'=>[:tower]
      }.transform_values(&:freeze).freeze
      attrs[:a_magic_protection]={
        'mana_cost'=>%w[100], 'requirements'=>[:magic_protection],
        'effect_target'=>%w[ask], 'effect_radius'=>%w[6], 'effect_range'=>%w[6],
        'effect'=>%w[protection 20 50]
      }.transform_values(&:freeze).freeze
      attrs[:temple]=attrs.fetch(:temple).merge(
        'can_research'=>(attrs[:temple]['can_research']+[:magic_protection]).freeze).freeze
      attrs[:priest]=attrs.fetch(:priest).merge(
        'can_use'=>(attrs[:priest]['can_use']+[:a_magic_protection]).freeze).freeze
      attrs[:rune_circle]=attrs.fetch(:temple).merge(
        'cost'=>%w[30 10].freeze,'time_cost'=>%w[120].freeze,'hp_max'=>%w[300].freeze,
        'armor'=>%w[0].freeze,'requirements'=>[:temple].freeze,
        'can_train'=>[].freeze,'can_research'=>[].freeze,'can_upgrade_to'=>[].freeze,
        'transport_capacity'=>%w[1].freeze).freeze
      attrs[:worker]=attrs.fetch(:worker).merge(
        'can_build'=>(attrs[:worker]['can_build']+[:rune_circle]).freeze).freeze
    end
  end
end
