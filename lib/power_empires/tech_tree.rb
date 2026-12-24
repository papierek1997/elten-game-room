# frozen_string_literal: true
require 'json'
require 'base64'
require 'zlib'
require_relative 'original_layouts'
require_relative 'fleet_rules'
require_relative 'magic_rules'

module GameRoomPowerEmpires
  # One catalogue serves the command validator, controls, computer, starting
  # assets and automatic production. Map-specific additions never escape the
  # associated battle (not even when two matches run in the same process).
  class TechTree
    ALIASES={peasant: :worker,footman: :infantry,knight: :rider,new_flyingmachine: :air_transport,
      flyingmachine: :gunship,townhall: :hall,lumbermill: :mill,blacksmith: :forge,dragonslair: :lair,
      magestower: :tower,necropolis: :crypt,guardtower: :guard,scouttower: :watchpost,cannontower: :cannon_tower,
      darkarcher: :dark_archer,melee_weapon: :steel,melee_armor: :mail,archer_weapon: :shafts,archer_armor: :leathers,
      archer_range: :longbows,horse_speed: :horseshoes,u_meteors: :storm,u_deadly_fog: :blight,u_recall: :recall,
      u_resurrection: :resurrection,u_conversion: :conversion,u_summon_dragon: :summon_dragon,u_exorcism: :exorcism,
      u_teleportation: :teleportation,superhealer: :restoration,exorcism: :exorcism_field}.freeze
    LIST_ATTRS=%w[requirements can_build can_train can_upgrade_to can_research can_use is_a].freeze
    EMPTY=[].freeze
    attr_reader :layer
    def self.kind(id); ALIASES.fetch(id.to_sym,id.to_sym); end
    def self.for(id=nil)
      key=case id.to_s
      when 'jl4' then 'quarry'
      when %r{\Aorc/} then 'orc'
      else 'base'
      end
      for_layer(key)
    end
    def self.for_layer(key)
      return unless %w[base orc quarry].include?(key)
      (@instances||={})[key] ||= new(key)
    end
    def initialize(layer)
      @layer=layer.freeze
      source={}
      ['base',layer].uniq.each do |name|
        data=JSON.parse(Zlib.inflate(Base64.strict_decode64(OriginalLayouts::RULES.fetch(name))))
        data.each { |k,attrs| (source[k]||={}).merge!(attrs) }
      end
      resolve=lambda do |id|
        raw=source.fetch(id)
        parents=raw['is_a'] || EMPTY
        parents.reverse_each.with_object({}) { |p,h| h.merge!(resolve.call(p)) }.merge(raw)
      end
      @attrs={}
      source.each_key do |id|
        k=TechTree.kind(id)
        attrs=resolve.call(id)
        @attrs[k]=attrs.to_h do |attr,list|
          [attr,(LIST_ATTRS.include?(attr) ? list.map { |v| TechTree.kind(v) } : list).freeze]
        end.freeze
      end
      FleetRules.augment(@attrs)
      MagicRules.augment(@attrs)
      @provides=@attrs.to_h do |kind,attrs|
        p=Array(attrs['is_a']).dup
        p.each { |v| p.concat(Array(@attrs.fetch(v)['is_a']).reject { |t| p.include?(t) }) }
        [kind,([kind]+p).freeze]
      end.freeze
      @attrs.freeze
    end
    def list(kind,prop); @attrs[kind]&.fetch(prop,EMPTY) || EMPTY; end
    def property(kind,prop,default=nil); list(kind,prop).first || default; end
    def has?(kind); @attrs.key?(kind); end
    def classes(kind); @provides.fetch(kind,EMPTY); end
    # Use the authored rules for the economy, including inheritance. The
    # campaign and quarry introduce a few kinds that do not exist in base.
    def self.rule_for(kind)
      %w[base orc quarry].each { |layer| t=for_layer(layer); return t if t.has?(kind) }
      raise KeyError,kind.to_s
    end
    def self.price_and_time(kind)
      t=rule_for(kind)
      [t.list(kind,'cost').map(&:to_i),[(t.property(kind,'time_cost',0).to_f*4).round,1].max]
    end
    def self.upgrade_cost(from,to)
      a=World::BUILDINGS[from] || Training::UNITS.fetch(from)
      b=World::BUILDINGS[to] || Training::UNITS.fetch(to)
      [0,1].map { |i| [0,b[i]-a[i]].max }
    end
    # The player's reference uses the same prices and map overrides as an
    # actual order, including a quarry unit's stone and an upgrade's discount.
    def plans(producer)
      {'can_build'=>:build,'can_train'=>:train,'can_upgrade_to'=>:upgrade,'can_research'=>:research}.flat_map do |key,op|
        list(producer,key).filter_map do |kind|
          price=case op
            when :build then World::BUILDINGS[kind]&.first(2)
            when :train
              v=Training::UNITS[kind]
              [v[0],v[1],v[2],v[4]] if v
            when :research then Development::TECH[kind]&.slice(1,2)
            when :upgrade then TechTree.upgrade_cost(producer,kind) if World::BUILDINGS.key?(kind) || Training::UNITS.key?(kind)
            end
          [op,kind,price,list(kind,'requirements')] if price
        end
      end
    end
    def allows?(seat,kind,standing,known,forbidden)
      has?(kind) && !forbidden[seat].include?(kind) &&
        list(kind,'requirements').all? { |p| standing[seat][p].positive? || known[seat].key?(p) }
    end
  end
end
