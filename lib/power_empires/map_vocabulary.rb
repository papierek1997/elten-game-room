# frozen_string_literal: true
require_relative 'fleet_presentation'

module GameRoomPowerEmpires
  module MapVocabulary
    include FleetPresentation
    using GameRoomLocalization::Translations
    private
    def label(kind)
      return fleet_label(kind) if kind==:earthwork || FleetRules::TECHNOLOGIES.key?(kind)
      return magic_label(kind) if %i[rune_circle magic_protection summon_dragon].include?(kind)
      return map_terrain_label(kind) if TERRAIN_LABELS.include?(kind)
      case kind
      when :worker then p_('Power Empires map', 'Worker')
      when :infantry then p_('Power Empires map', 'Infantry')
      when :archer then p_('Power Empires map', 'Archer')
      when :rider then p_('Power Empires map', 'Rider')
      when :catapult then p_('Power Empires map', 'Catapult')
      when :air_transport then p_('Power Empires map', 'Air transport')
      when :gunship then p_('Power Empires map', 'Gunship')
      when :dragon then p_('Power Empires map', 'Dragon')
      when :mage then p_('Power Empires map', 'Mage')
      when :priest then p_('Power Empires map', 'Priest')
      when :necromancer then p_('Power Empires map', 'Necromancer')
      when :boat then p_('Power Empires map', 'Transport boat')
      when :destroyer then p_('Power Empires map', 'Destroyer')
      when :battleship then p_('Power Empires map', 'Battleship')
      when :submarine then p_('Power Empires map', 'Submarine')
      when :hall then p_('Power Empires map', 'Town hall')
      when :keep then p_('Power Empires map', 'Keep')
      when :castle then p_('Power Empires map', 'Castle')
      when :farm then p_('Power Empires map', 'Farm')
      when :barracks then p_('Power Empires map', 'Barracks')
      when :mill then p_('Power Empires map', 'Mill')
      when :forge then p_('Power Empires map', 'Forge')
      when :stables then p_('Power Empires map', 'Stables')
      when :workshop then p_('Power Empires map', 'Workshop')
      when :lair then p_('Power Empires map', 'Dragon nest')
      when :tower then p_('Power Empires map', 'Mage tower')
      when :temple then p_('Power Empires map', 'Temple')
      when :crypt then p_('Power Empires map', 'Crypt')
      when :shipyard then p_('Power Empires map', 'Shipyard')
      when :guard then p_('Power Empires map', 'Guard tower')
      when :watchpost then p_('Power Empires map', 'Scout tower')
      when :cannon_tower then p_('Power Empires map', 'Cannon tower')
      when :wall then p_('Power Empires map', 'Wall')
      when :gate then p_('Power Empires map', 'Gate')
      when :massive_wall then p_('Power Empires map', 'Fortified wall')
      when :massive_gate then p_('Power Empires map', 'Fortified gate')
      when :dark_archer then p_('Power Empires map', 'Dark archer')
      when :stone_golem then p_('Power Empires map', 'Stone golem')
      when :zombie then p_('Power Empires map', 'Zombie')
      when :skeleton then p_('Power Empires map', 'Skeleton')
      when :peon then p_('Power Empires map', 'Orc worker')
      when :grunt then p_('Power Empires map', 'Orc warrior')
      when :great_hall then p_('Power Empires map', 'Great hall')
      when :orc_barracks then p_('Power Empires map', 'Orc barracks')
      when :pig_farm then p_('Power Empires map', 'Pig farm')
      when :steel then p_('Power Empires map', 'Steel weapons')
      when :mail then p_('Power Empires map', 'Mail armour')
      when :shafts then p_('Power Empires map', 'Reinforced arrows')
      when :longbows then p_('Power Empires map', 'Longbows')
      when :horseshoes then p_('Power Empires map', 'Horseshoes')
      when :restoration then p_('Power Empires map', 'Restoration')
      when :recall then p_('Power Empires map', 'Recall')
      when :storm then p_('Power Empires map', 'Meteor shower')
      when :blight then p_('Power Empires map', 'Blight')
      when :vision then p_('Power Empires map', 'Reveal this sector')
      when :raise_dead then p_('Power Empires map', 'Raise the dead')
      when :resurrection then p_('Power Empires map', 'Resurrection')
      when :exorcism then p_('Power Empires map', 'Exorcism')
      when :conversion then p_('Power Empires map', 'Conversion')
      when :leathers then p_('Power Empires map', 'Archer armour')
      else raise KeyError, "unknown Power Empires label: #{kind.inspect}"
      end
    end
    TERRAIN_LABELS=%i[meadow dense_forest ocean plain forest cave mountain pass bridge ford marsh lake sea river].freeze
    def map_terrain_label(kind)
      case kind
      when :meadow then p_('Power Empires map', 'Meadow')
      when :dense_forest then p_('Power Empires map', 'Dense forest')
      when :ocean then p_('Power Empires map', 'Ocean')
      when :plain then p_('Power Empires map', 'Plain')
      when :forest then p_('Power Empires map', 'Forest')
      when :cave then _('Cave')
      when :mountain then p_('Power Empires map', 'Mountain')
      when :pass then p_('Power Empires map', 'Pass')
      when :bridge then p_('Power Empires map', 'Bridge')
      when :ford then p_('Power Empires map', 'Ford')
      when :marsh then p_('Power Empires map', 'Marsh')
      when :lake then p_('Power Empires map', 'Lake')
      when :sea then p_('Power Empires map', 'Sea')
      when :river then p_('Power Empires map', 'River')
      end
    end
    def magic_label(kind)
      return p_('Power Empires map', 'Summon dragons') if kind==:summon_dragon
      kind==:rune_circle ? p_('Power Empires map', 'Runic circle') : p_('Power Empires map', 'Protection from magic')
    end
    def detail_name(part=@detail)
      x,y=part
      [[_('Northwest'),_('North'),_('Northeast')],[_('West'),_('Centre'),_('East')],
        [_('Southwest'),_('South'),_('Southeast')]][y+1][x+1]
    end
    def sector_direction(point)
      detail_name(Terrain.offset(point).map { |v| (v*3).round.clamp(-1,1) })
    end
    def terrain_label(kind)
      kind==:meadow ? p_('Power Empires terrain','Meadows') : label(kind)
    end
  end
end
