module GameRoomDeathmatch
  module MapCatalog
    RECOMMENDATIONS = {
      'power_hill_courtyard' => {min_players: 2, max_players: 8},
      'arena' => {min_players: 2, max_players: 2},
      'rtr_apartment' => {min_players: 2, max_players: 3},
      'rtr_arena' => {min_players: 2, max_players: 8},
      'rtr_base' => {min_players: 2, max_players: 8},
      'rtr_battle_field' => {min_players: 2, max_players: 8},
      'rtr_beach' => {min_players: 2, max_players: 8},
      'rtr_bikemap' => {min_players: 2, max_players: 8},
      'rtr_randomness' => {min_players: 2, max_players: 2},
      'rtr_deadlynight' => {min_players: 3, max_players: 8},
      'rtr_building' => {min_players: 2, max_players: 8},
      'rtr_buu420map1' => {min_players: 2, max_players: 8},
      'rtr_clocktower' => {min_players: 2, max_players: 6},
      'rtr_clocktower_wider' => {min_players: 2, max_players: 6},
      'rtr_club' => {min_players: 2, max_players: 8},
      'rtr_destruction' => {min_players: 2, max_players: 5},
      'rtr_destructionv2' => {min_players: 2, max_players: 5},
      'rtr_house' => {min_players: 2, max_players: 6},
      'rtr_in_the_crosshairs' => {min_players: 3, max_players: 8},
      'rtr_justins_house' => {min_players: 2, max_players: 8},
      'rtr_map_request_1' => {min_players: 2, max_players: 7},
      'rtr_masonsplace' => {min_players: 2, max_players: 2},
      'rtr_newhousemap' => {min_players: 2, max_players: 2},
      'rtr_outside' => {min_players: 2, max_players: 7},
      'rtr_park' => {min_players: 3, max_players: 8},
      'rtr_perilous' => {min_players: 2, max_players: 8},
      'rtr_shipdock' => {min_players: 2, max_players: 2},
      'rtr_sizemap' => {min_players: 2, max_players: 2},
      'rtr_something' => {min_players: 2, max_players: 2},
      'rtr_cafe' => {min_players: 3, max_players: 8},
      'rtr_squaremap' => {min_players: 2, max_players: 2},
      'rtr_street' => {min_players: 2, max_players: 8},
      'rtr_the_actual_rode_to_rage' => {min_players: 6, max_players: 8},
      'rtr_corridor' => {min_players: 2, max_players: 4},
      'rtr_hm2' => {min_players: 2, max_players: 3},
      'rtr_housemap' => {min_players: 2, max_players: 2},
      'rtr_housemap2' => {min_players: 2, max_players: 3},
      'rtr_the_kill_zone' => {min_players: 2, max_players: 8},
      'rtr_capture_the_flag' => {min_players: 2, max_players: 8},
      'rtr_the_smell_of_smoke' => {min_players: 2, max_players: 8},
      'rtr_buu420map3' => {min_players: 4, max_players: 8},
      'rtr_factory' => {min_players: 2, max_players: 8},
      'rtr_tutorial' => {min_players: 2, max_players: 2},
      'rtr_watery' => {min_players: 2, max_players: 8}
    }

    CORRECTIONS = {
      'rtr_apartment' => {reachable_loot: true, added_doors: [[7, 28, 'adoor']]},
      'rtr_building' => {reachable_loot: true},
      'rtr_bikemap' => {added_doors: [[0, 33, 'default'], [0, 34, 'default'], [0, 35, 'default'], [1, 33, 'default']]},
      'rtr_club' => {added_doors: [[38, 88, 'default']]},
      'rtr_hm2' => {reachable_loot: true, added_doors: [[21, 27, 'default']]},
      'rtr_masonsplace' => {added_doors: [[8, 14, 'default']]},
      'rtr_justins_house' => {reachable_loot: true,
        door_labels: {[38, 46] => 'hdoor', [53, 40] => 'jjbathdoor', [56, 38] => 'jbdoor1'}},
      'rtr_perilous' => {reachable_loot: true},
      'rtr_housemap2' => {reachable_loot: true}
    }

    REMOVED = %w[rtr_sizemap rtr_squaremap]
  end
end
