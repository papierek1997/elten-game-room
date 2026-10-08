module GameRoomDeathmatch
  module Professions
    IDS = %w[soldier berserker partisan mercenary].freeze
    COMMON = [2, 4, 5, 6, 9].freeze
    DATA = {
      'soldier' => {health: 100, speed: 6.0, medkit: 25, steps: 30, start: 0, ammo: 1,
        slots: [0, nil, 2, nil, 4, 5, 6, 7, 8, 9, 10, 11]},
      'berserker' => {health: 100, speed: 6.0, medkit: 5, steps: 30, start: 0, ammo: 1,
        slots: [0, 1, 2, nil, 4, 5, 6, 7, 8, 9, 10, nil], reload: [[30, 0.3], [50, 0.5], [75, 0.8]],
        resistance_below: 50, resistance: 0.8, melee: 1.25, kill_heal: [[10, 40], [40, 30], [100, 20]], kill_heal_rest: 10,
        rage: 3.0, rage_speed: 1.2,
        dash_distance: 5.0, dash_time: 0.2, dash_cooldown: 8.0, charge_armor: 0.5, charge_armor_after: 0.5,
        charge_stun: 0.5, charge_stun_reach: 1.5},
      'partisan' => {health: 100, speed: 7.1, medkit: 25, steps: 21, start: 13, ammo: 1,
        slots: [13, 14, 2, 15, 4, 5, 6, 16, nil, 9, nil, nil], cure: true,
        poison_damage: 5, poison_interval: 2.0, poison_duration: 10.0, arrow_speed: 30.0, arrow_radius: 0.7,
        dash_distance: 5.0, dash_time: 0.2, dash_cooldown: 4.0},
      'mercenary' => {health: 125, speed: 4.8, medkit: 25, steps: 40, start: 0, ammo: 2,
        slots: [0, 1, 2, 3, 4, 5, 6, 12, 8, 9, nil, nil], entrench: 1.0, resistance: 0.75}
    }.transform_values do |value|
      value[:slots].freeze
      value[:reload]&.each(&:freeze)&.freeze
      value[:kill_heal]&.each(&:freeze)&.freeze
      value.freeze
    end.freeze
    SOUNDS = {
      bow_shot: 'deathmatch_arrow_flight_hit', bow_ready: 'deathmatch_bow_ready',
      arrow_flight: 'deathmatch_arrow_flight',
      arrow_flight_hit: 'deathmatch_arrow_flight_hit', arrow_wall: 'deathmatch_arrow_wall',
      revolver_shot: 'deathmatch_revolver_shot', revolver_reload: 'deathmatch_revolver_reload',
      sniper_shot: 'deathmatch_sniper_shot', sniper_reload: 'deathmatch_sniper_reload',
      throwing_knife_throw: 'deathmatch_throwing_knife_throw', throwing_knife_hit: 'deathmatch_throwing_knife_hit',
      charge_stomp: 'deathmatch_charge_stomp', berserker_roar: 'deathmatch_berserker_roar',
      heartbeat_beat: 'deathmatch_heartbeat_beat', dodge: 'deathmatch_dodge', poison_tick: 'deathmatch_radar',
      poison_expired: 'deathmatch_poison_expired', empty_click: 'deathmatch_empty_click', entrench: 'deathmatch_entrench',
      stun: 'deathmatch_stun'
    }.freeze

    def self.fetch(id)
      DATA.fetch(id || 'soldier')
    end

    def self.weapons(id)
      fetch(id)[:slots].compact
    end

    def self.allowed?(profession, weapon)
      weapons(profession).include?(weapon)
    end
  end
end
