# frozen_string_literal: true

module GameRoomPowerEmpires
  # Local additions to the authored tree. Prices use seconds here; the tree
  # converts them to the world's four logical ticks per second.
  module FleetRules
    SHIPS=%i[boat destroyer battleship submarine].freeze
    # Unarmed carriers eligible for firing positions. A submarine carries
    # passengers but fights with its own weapon only.
    TRANSPORTS=%i[boat air_transport].freeze
    ARCHERS=%i[archer dark_archer skeleton].freeze
    CASTERS=%i[mage necromancer].freeze
    MODES=%i[default archers mixed magic].freeze
    HULL={boat:[45,1],destroyer:[60,2],battleship:[60,2],submarine:[55,2],air_transport:[45,1]}.freeze
    REFIT={boat:[3,3,40],destroyer:[6,2,60],battleship:[8,5,120],submarine:[6,2,60],air_transport:[3,3,40]}.freeze
    FORTIFICATION_REQUIREMENTS={earthwork:[:hall],wall:[:keep],massive_wall:[:castle],
      gate:[],massive_gate:[:hall]}.transform_values(&:freeze).freeze
    # Unsettled equipment prices are deliberately centralised for playtesting.
    TECHNOLOGIES={
      incendiary:[:forge,12,15,120,[:shafts]],
      hull:[:shipyard,30,50,150,[:forge]],
      fireproof:[:shipyard,20,30,120,[:forge]],
      deck_positions:[:shipyard,15,20,90,[:mill]],
      air_hull:[:workshop,30,50,150,[:forge]],
      air_fireproof:[:workshop,20,30,120,[:forge]],
      air_positions:[:workshop,15,20,90,[:mill]]
    }.freeze
    module_function
    def maximum_health(kind,equipment)
      hull=HULL[kind]
      return hull.first if hull && equipment && (equipment.include?(:hull) || equipment.include?(:air_hull))
      World::TROOPS[kind]&.first || World::BUILDINGS.fetch(kind)[3]
    end
    def equipment(kind)
      return %i[air_hull air_fireproof air_positions] if kind==:air_transport
      return [] unless SHIPS.include?(kind)
      kind==:boat ? %i[hull fireproof deck_positions] : %i[hull fireproof]
    end
    def retrofit_price(kind,tech)
      return REFIT.fetch(kind) if %i[hull air_hull].include?(tech)
      tech==:fireproof || tech==:air_fireproof ? [3,5,40] : [3,4,40]
    end
    def augment(attrs)
      TECHNOLOGIES.each do |tech,(lab,g,w,seconds,requirements)|
        attrs[tech]={'class'=>['upgrade'].freeze,'cost'=>[g.to_s,w.to_s].freeze,'time_cost'=>[seconds.to_s].freeze,
          'requirements'=>requirements.freeze}.freeze
        attrs[lab]=attrs.fetch(lab).merge('can_research'=>(Array(attrs[lab]['can_research'])+[tech]).freeze).freeze
      end
      attrs[:earthwork]=attrs.fetch(:wall).merge('cost'=>%w[3 0].freeze,'time_cost'=>['30'].freeze,
        'hp_max'=>['200'].freeze,'transport_capacity'=>['2'].freeze,
        'can_upgrade_to'=>[:wall].freeze).freeze
      FORTIFICATION_REQUIREMENTS.each do |kind,required|
        attrs[kind]=attrs.fetch(kind).merge('requirements'=>required).freeze
      end
      {gate:2,massive_gate:4,submarine:12}.each do |kind,capacity|
        attrs[kind]=attrs.fetch(kind).merge('transport_capacity'=>[capacity.to_s].freeze).freeze
      end
      attrs[:submarine]=attrs.fetch(:submarine).merge('food_cost'=>%w[3].freeze).freeze
      %i[worker peon].each do |kind|
        next unless attrs[kind]
        attrs[kind]=attrs[kind].merge('can_build'=>Array(attrs[kind]['can_build']).map { |k| k==:wall ? :earthwork : k }.freeze).freeze
      end
    end
  end
end
