=begin Elten3AppInfo
{
  "id": "c24d98cc-9ccd-4d50-b801-459da324ff60",
  "name": "Power Games",
  "description": "Accessible multiplayer games for ELTEN users.",
  "version": "2.0.7",
  "build_id": "291",
  "EltenAPIVersion": "3.0.5",
  "main_language": "en",
  "supported_languages": ["en", "pl", "cs", "es", "ru"],
  "localized_descriptions": {
    "pl": "Dostępne gry wieloosobowe dla użytkowników ELTEN-a.",
    "cs": "Přístupné hry pro více hráčů v ELTENu.",
    "es": "Juegos multijugador accesibles para usuarios de ELTEN.",
    "ru": "Доступные многопользовательские игры для пользователей ELTEN."
  },
  "author": "papierek",
  "main": "__app.rb",
  "main_class": "EltenGameRoom",
  "platforms": ["all"],
  "menu": {
    "main": "Power Games"
  },
  "required_assets": {
    "sounds": [
      "auction_gavel", "auction_chest", "auction_call_low", "auction_call_high",
      "billiards_cue", "billiards_collision", "billiards_cushion", "billiards_pocket",
      "connect", "disconnect", "chatmsg", "notice", "table_notice", "invitation_rejected", "conference_created", "buzzer", "buzzer2", "quiz_wrong_answer", "bingo_draw", "roulette_spin", "roulette_chips", "duck_challenge", "duck_question", "duck_countdown", "duck_quack", "duck_correct", "duck_frozen",
      "power_empires_1000", "power_empires_1003", "power_empires_1008", "power_empires_1012", "power_empires_1016",
      "power_empires_1027", "power_empires_1029", "power_empires_1031", "power_empires_1034", "power_empires_1035",
      "power_empires_1036", "power_empires_1037", "power_empires_1038", "power_empires_1039", "power_empires_1040",
      "power_empires_1041", "power_empires_1042", "power_empires_1043", "power_empires_1046", "power_empires_1047",
      "power_empires_1048", "power_empires_1049", "power_empires_1051", "power_empires_1052",
      "power_empires_1053", "power_empires_1054", "power_empires_1055", "power_empires_1056", "power_empires_1057",
      "power_empires_1058", "power_empires_1059", "power_empires_1060", "power_empires_1061", "power_empires_1062",
      "power_empires_1063", "power_empires_1065", "power_empires_1067", "power_empires_1068",
      "power_empires_1069", "power_empires_1070", "power_empires_1078", "power_empires_1079", "power_empires_1082",
      "power_empires_1083", "power_empires_1084", "power_empires_1085", "power_empires_1087", "power_empires_1088",
      "power_empires_1089", "power_empires_1090", "power_empires_1091", "power_empires_1092", "power_empires_1093",
      "power_empires_1097", "power_empires_1098", "power_empires_1099", "power_empires_1100", "power_empires_1194",
      "power_empires_1195", "power_empires_1196", "power_empires_1200", "power_empires_1300", "power_empires_1301",
      "power_empires_1302", "power_empires_1303", "power_empires_1304", "power_empires_1305", "power_empires_1306",
      "power_empires_1309", "power_empires_1310", "power_empires_1311",
      "power_empires_1312", "power_empires_1313", "power_empires_1314", "power_empires_1316", "power_empires_1317",
      "power_empires_1318", "power_empires_1319", "power_empires_1320", "power_empires_1322",
      "power_empires_1323", "power_empires_1324", "power_empires_1328", "power_empires_1330",
      "power_empires_1331", "power_empires_1332", "power_empires_1333", "power_empires_1334", "power_empires_1335",
      "power_empires_1336", "power_empires_1337", "power_empires_1339", "power_empires_1341", "power_empires_1342",
      "power_empires_1343", "power_empires_1344", "power_empires_1345", "power_empires_1346", "power_empires_1347",
      "power_empires_1348", "power_empires_1349", "power_empires_1350", "power_empires_6000", "power_empires_6001",
      "power_empires_6002", "power_empires_6003", "power_empires_6004", "power_empires_6005", "power_empires_6006",
      "power_empires_6007", "power_empires_6008", "power_empires_6009", "power_empires_6010", "power_empires_6100",
      "power_empires_6101", "power_empires_6102", "power_empires_6103", "power_empires_6104", "power_empires_6105",
      "power_empires_6106", "power_empires_6107", "power_empires_6108", "power_empires_6109", "power_empires_6110",
      "power_empires_6111", "power_empires_6112", "power_empires_6113", "power_empires_6114",
      "power_empires_6115", "power_empires_6116", "power_empires_6117", "power_empires_6118",
      "power_empires_6119", "power_empires_6120", "power_empires_6121", "power_empires_6122", "power_empires_6123",
      "power_empires_11100", "power_empires_11194",
      "power_empires_11195", "power_empires_11196", "power_empires_11200", "power_empires_11309", "power_empires_11310",
      "power_empires_16000", "power_empires_16001", "power_empires_16002", "power_empires_16003", "power_empires_16004",
      "power_empires_16005", "power_empires_16006", "power_empires_16007", "power_empires_16008", "power_empires_16009",
      "power_empires_16010", "power_empires_16100", "power_empires_16101", "power_empires_16102", "power_empires_16103",
      "power_empires_16104", "power_empires_16105", "power_empires_16106", "power_empires_16107", "power_empires_16108",
      "power_empires_16109", "power_empires_16110", "power_empires_21100", "power_empires_21194", "power_empires_21195",
      "power_empires_21196", "power_empires_21200", "power_empires_21309", "power_empires_21310", "power_empires_26000",
      "power_empires_26001", "power_empires_26002", "power_empires_26003", "power_empires_26004", "power_empires_26005",
      "power_empires_26006", "power_empires_26007", "power_empires_26008", "power_empires_26009", "power_empires_26010",
      "power_empires_26100", "power_empires_26101", "power_empires_26102", "power_empires_26103", "power_empires_26104",
      "power_empires_26105", "power_empires_26106", "power_empires_26107", "power_empires_26108", "power_empires_26109",
      "power_empires_26110", "power_empires_31100", "power_empires_31194", "power_empires_31195", "power_empires_31196",
      "power_empires_31200", "power_empires_31309", "power_empires_31310", "power_empires_36000", "power_empires_36001",
      "power_empires_36002", "power_empires_36003", "power_empires_36004", "power_empires_36005", "power_empires_36006",
      "power_empires_36007", "power_empires_36008", "power_empires_36009", "power_empires_36010", "power_empires_36100",
      "power_empires_36101", "power_empires_36102", "power_empires_36103", "power_empires_36104", "power_empires_36105",
      "power_empires_36106", "power_empires_36107", "power_empires_36108", "power_empires_36109", "power_empires_36110",
      "duck_final_lap", "duck_shot", "darts_hit_1", "darts_hit_2", "darts_hit_3", "darts_hit_4", "darts_hit_5", "darts_edge", "darts_limit", "darts_throw", "darts_applause", "darts_consolation", "darts_locator_round", "darts_locator_clear", "darts_locator_bright", "duck_note_c", "duck_memory_bark", "duck_memory_bell", "duck_memory_drop", "duck_memory_clap", "duck_memory_zip",
      "duck_rhythm_f", "duck_rhythm_j", "war_open", "ding", "shuffle", "round_finished", "scopa", "scopa_deal", "scopa_take", "draw", "draw2", "bouillabaisse_rank", "bouillabaisse_card",
      "farkle", "cht-roll-dice", "cht-bank", "cht-lost-points", "cht-cat-minus-8", "cht-cat-plus-8",
      "five_dice_zero",
      "five_dice_record", "five_dice_bonus", "five_dice_doubled",
      "kosciane_column_1_bonus", "kosciane_column_1_doubled",
      "kosciane_column_2_bonus", "kosciane_column_2_doubled",
      "kosciane_column_3_bonus", "kosciane_column_3_doubled",
      "kosciane_column_4_bonus", "kosciane_column_4_doubled",
      "kosciane_column_5_bonus", "kosciane_column_5_doubled",
      "kosciane_column_6_bonus", "kosciane_column_6_doubled",
      "kosciane_column_1", "kosciane_column_1_draw2", "kosciane_column_1_lose3", "kosciane_column_1_win1", "kosciane_column_1_win2",
      "kosciane_column_2", "kosciane_column_2_draw2", "kosciane_column_2_lose3", "kosciane_column_2_win1", "kosciane_column_2_win2",
      "kosciane_column_3", "kosciane_column_3_draw2", "kosciane_column_3_lose3", "kosciane_column_3_win1", "kosciane_column_3_win2",
      "kosciane_column_4", "kosciane_column_4_draw2", "kosciane_column_4_lose3", "kosciane_column_4_win1", "kosciane_column_4_win2",
      "kosciane_column_5", "kosciane_column_5_draw2", "kosciane_column_5_lose3", "kosciane_column_5_win1", "kosciane_column_5_win2",
      "kosciane_column_6", "kosciane_column_6_draw2", "kosciane_column_6_lose3", "kosciane_column_6_win1", "kosciane_column_6_win2",
      "hit1", "hit_ship1", "hit_ship2", "rocket_launch1", "rocket_launch2", "rocket_launch3", "rocket_miss",
      "interception", "lose1", "lose3", "play", "play2", "replay",
      "reverse", "reverse3", "roll", "skip", "win1", "win2",
      "farkle_bank", "poker_fold", "poker_check", "poker_call", "poker_raise", "poker_all_in", "poker_pot",
      "ninety3366", "1000_mariage", "tysiac_surrender", "tysiac_contract_made", "tysiac_contract_failed", "win_party", "lose_party",
      "domino_refill", "domino_move_tile", "domino_take_chip", "card-shuffle",
      "krowa-race", "krowa-word-tower", "krowa-single", "krowa-opponent-guessed",
      "krowa-duplicate", "krowa-unknown", "krowa-length", "krowa-success",
      "pong_ball", "pong_hit", "pong_wall", "pong_move", "pong_op_move", "pong_edge", "pong_goal",
      "pong_move_double",
      "pong_shield_on", "pong_shield_off", "pong_shield_hit", "pong_invisible",
      "pong_goal1", "pong_goal2", "pong_goal3", "pong_goal4", "pong_goal5",
      "pong_goal6", "pong_goal7", "pong_goal8", "pong_score1", "pong_score2",
      "pong_score3", "pong_score4", "pong_scores", "pong_number0", "pong_number1",
      "pong_number2", "pong_number3", "pong_number4", "pong_number5", "pong_number6",
      "pong_number7", "pong_number8", "pong_number9", "pong_number10", "pong_number11",
      "pong_number12", "pong_number13", "pong_number14", "pong_number15", "pong_number16",
      "pong_number17", "pong_number18", "pong_number19", "pong_number20", "pong_number21",
      "pong_op_hit",
      "pong_op_edge",
      "pong_op_shield_on",
      "pong_op_shield_off",
      "pong_gamestart",
      "pong_youwin",
      "pong_theywin",
      "pong_own_shield_hit1",
      "pong_op_shield_hit1",
      "pong_own_shield_hit2",
      "pong_op_shield_hit2",
      "pong_own_shield_hit3",
      "pong_op_shield_hit3",
      "pong_own_shield_hit4",
      "pong_op_shield_hit4",
      "pong_own_shield_hit5",
      "pong_op_shield_hit5",
      "pong_own_shield_hit6",
      "pong_op_shield_hit6",
      "pong_own_shield_hit7",
      "pong_op_shield_hit7",
      "pong_own_shield_hit8",
      "pong_op_shield_hit8",
      "pong_own_shield_hit9",
      "pong_op_shield_hit9",
      "pong_own_shield_hit10",
      "pong_op_shield_hit10",
      "pong_echo_noise_left",
      "pong_echo_noise_right",
      "pong_echo_tone_left",
      "pong_echo_tone_right",
      "audio_ball_up",
      "audio_ball_left",
      "audio_ball_down",
      "audio_ball_prepare",
      "audio_ball_stopped",
      "audio_ball_wrong_turn",
      "audio_ball_audiodisc_up",
      "audio_ball_audiodisc_center",
      "audio_ball_audiodisc_down",
      "audio_ball_audiodisc_ready",
      "audio_ball_audiodisc_stop",
      "audio_ball_audiodisc_goal",
      "mille_accident",
      "mille_red_light",
      "mille_dirty_trick",
      "mille_distance_25",
      "mille_distance_50",
      "mille_distance_75",
      "mille_distance_100",
      "mille_distance_200",
      "mille_driving_ace",
      "mille_fuel_drain",
      "mille_counterflow",
      "mille_puncture_proof",
      "mille_refuel",
      "mille_right_of_way",
      "mille_start",
      "mille_tire_puncture",
      "mille_wheel_change",
      "mille_repair",
      "mille_speed_limit",
      "mille_end_speed_limit",
      "mille_extra_tank",
      "mille_end_counterflow",
      "mille_instant_repair",
      "typing_error_1",
      "typing_error_2",
      "typing_error_3",
      "typing_error_4",
      "typing_error_5",
      "typing_endgame",
      "typing_survival_easy",
      "typing_survival_medium",
      "typing_survival_hard",
      "deathmatch_step1",
      "deathmatch_step2",
      "deathmatch_shot",
      "deathmatch_reload",
      "deathmatch_empty",
      "deathmatch_hit",
      "deathmatch_death",
      "rtr_voice_player_pain2",
      "rtr_voice_player_pain3",
      "rtr_voice_player_death2",
      "rtr_voice_ai1_pain1",
      "rtr_voice_ai1_pain2",
      "rtr_voice_ai1_pain3",
      "rtr_voice_ai1_death1",
      "rtr_voice_ai1_death2",
      "rtr_voice_ai2_pain1",
      "rtr_voice_ai2_pain2",
      "rtr_voice_ai2_pain3",
      "rtr_voice_ai2_death1",
      "rtr_voice_ai2_death2",
      "rtr_voice_ai3_pain1",
      "rtr_voice_ai3_pain2",
      "rtr_voice_ai3_pain3",
      "rtr_voice_ai3_death1",
      "rtr_voice_ai3_death2",
      "rtr_voice_ai4_pain1",
      "rtr_voice_ai4_pain2",
      "rtr_voice_ai4_pain3",
      "rtr_voice_ai4_death1",
      "rtr_voice_ai4_death2",
      "rtr_voice_ai5_pain1",
      "rtr_voice_ai5_pain2",
      "rtr_voice_ai5_pain3",
      "rtr_voice_ai5_death1",
      "rtr_voice_ai5_death2",
      "rtr_voice_ai6_pain1",
      "rtr_voice_ai6_pain2",
      "rtr_voice_ai6_pain3",
      "rtr_voice_ai6_death1",
      "rtr_voice_ai6_death2",
      "rtr_voice_ai7_pain1",
      "rtr_voice_ai7_pain2",
      "rtr_voice_ai7_pain3",
      "rtr_voice_ai7_death1",
      "rtr_voice_ai7_death2",
      "rtr_voice_radio4_pain1",
      "rtr_voice_radio4_pain2",
      "rtr_voice_radio4_pain3",
      "rtr_voice_radio4_death1",
      "rtr_voice_radio4_death2",
      "rtr_voice_radio5_pain1",
      "rtr_voice_radio5_pain2",
      "rtr_voice_radio5_pain3",
      "rtr_voice_radio5_death1",
      "rtr_voice_radio5_death2",
      "deathmatch_spawn",
      "deathmatch_bump",
      "deathmatch_radar",
      "deathmatch_locate",
      "deathmatch_radar_friend",
      "deathmatch_radar_back",
      "deathmatch_locate_back",
      "deathmatch_radar_friend_back",
      "deathmatch_target_lock",
      "deathmatch_charge_stomp",
      "deathmatch_berserker_roar",
      "deathmatch_heartbeat_loop",
      "deathmatch_heartbeat_beat",
      "deathmatch_poison_expired",
      "deathmatch_bow_ready",
      "deathmatch_arrow_flight",
      "deathmatch_arrow_flight_hit",
      "deathmatch_arrow_wall",
      "deathmatch_dodge",
      "deathmatch_empty_click",
      "deathmatch_sniper_shot",
      "deathmatch_sniper_reload",
      "deathmatch_revolver_shot",
      "deathmatch_revolver_reload",
      "deathmatch_throwing_knife_throw",
      "deathmatch_throwing_knife_hit",
      "deathmatch_entrench",
      "deathmatch_stun",
      "deathmatch_jump",
      "rtr_door_default_open",
      "rtr_door_default_close",
      "rtr_door_default_loop",
      "rtr_door_adoor_open",
      "rtr_door_adoor_close",
      "rtr_door_adoor_loop",
      "rtr_door_hdoor_open",
      "rtr_door_hdoor_close",
      "rtr_door_hdoor_loop",
      "rtr_door_jbdoor1_open",
      "rtr_door_jbdoor1_close",
      "rtr_door_jbdoor1_loop",
      "rtr_door_rdoor_open",
      "rtr_door_rdoor_close",
      "rtr_door_rdoor_loop",
      "rtr_door_sdoor_open",
      "rtr_door_sdoor_close",
      "rtr_door_sdoor_loop",
      "rtr_present_health_loop",
      "rtr_present_health_take",
      "rtr_present_weapon_loop",
      "rtr_present_weapon_take",
      "rtr_present_spawn",
      "rtr_weapon_name_mk14",
      "rtr_weapon_name_m60",
      "rtr_weapon_name_soss90",
      "rtr_weapon_name_mg4",
      "rtr_weapon_name_fists",
      "rtr_weapon_name_doom90",
      "rtr_weapon_name_shotgun",
      "rtr_weapon_name_mp5",
      "rtr_weapon_name_ak47",
      "rtr_weapon_name_knife",
      "rtr_weapon_name_m16",
      "rtr_weapon_name_mj420",
      "rtr_weapon_name_uncle_susi",
      "rtr_weapon_name_bow",
      "rtr_weapon_name_revolver",
      "rtr_weapon_name_sniper",
      "rtr_weapon_name_throwing_knives",
      "rtr_weapon_1_fire",
      "rtr_weapon_1_reload",
      "rtr_weapon_1_empty",
      "rtr_weapon_2_fire",
      "rtr_weapon_2_reload",
      "rtr_weapon_2_empty",
      "rtr_weapon_3_fire",
      "rtr_weapon_3_reload",
      "rtr_weapon_3_empty",
      "rtr_weapon_5_fire",
      "rtr_weapon_5_reload",
      "rtr_weapon_5_empty",
      "rtr_weapon_6_fire",
      "rtr_weapon_6_reload",
      "rtr_weapon_6_empty",
      "rtr_weapon_7_fire",
      "rtr_weapon_7_reload",
      "rtr_weapon_7_empty",
      "rtr_weapon_8_fire",
      "rtr_weapon_8_reload",
      "rtr_weapon_8_empty",
      "rtr_weapon_10_fire",
      "rtr_weapon_10_reload",
      "rtr_weapon_10_empty",
      "rtr_weapon_11_fire",
      "rtr_weapon_11_reload",
      "rtr_weapon_11_empty",
      "rtr_weapon_12_fire",
      "rtr_weapon_12_reload",
      "rtr_weapon_12_empty",
      "rtr_weapon_0_draw",
      "rtr_weapon_1_draw",
      "rtr_weapon_2_draw",
      "rtr_weapon_3_draw",
      "rtr_weapon_5_draw",
      "rtr_weapon_6_draw",
      "rtr_weapon_7_draw",
      "rtr_weapon_8_draw",
      "rtr_weapon_10_draw",
      "rtr_weapon_11_draw",
      "rtr_weapon_12_draw",
      "rtr_weapon_9_draw",
      "rtr_weapon_4_fire",
      "rtr_weapon_4_fire2",
      "rtr_weapon_4_fire3",
      "rtr_weapon_9_fire",
      "rtr_weapon_9_fire2",
      "rtr_weapon_9_fire3",
      "rtr_rico_1",
      "rtr_rico_2",
      "rtr_rico_3",
      "rtr_rico_4",
      "rtr_rico_5",
      "rtr_rico_6",
      "rtr_rico_7",
      "rtr_rico_8",
      "rtr_rico_9",
      "rtr_rico_10",
      "deathmatch_boundary",
      "deathmatch_step_2_1",
      "deathmatch_step_2_2",
      "deathmatch_step_3_1",
      "deathmatch_step_3_2",
      "deathmatch_step_4_1",
      "deathmatch_step_4_2",
      "deathmatch_step_5_1",
      "deathmatch_step_5_2",
      "deathmatch_step_6_1",
      "deathmatch_step_6_2",
      "deathmatch_step_7_1",
      "deathmatch_step_7_2",
      "deathmatch_step_8_1",
      "deathmatch_step_8_2",
      "deathmatch_step_9_1",
      "deathmatch_step_9_2",
      "deathmatch_step_10_1",
      "deathmatch_step_10_2",
      "deathmatch_step_11_1",
      "deathmatch_step_11_2",
      "deathmatch_step_12_1",
      "deathmatch_step_12_2",
      "deathmatch_step_13_1",
      "deathmatch_step_13_2",
      "deathmatch_step_14_1",
      "deathmatch_step_14_2",
      "deathmatch_step_15_1",
      "deathmatch_step_15_2",
      "deathmatch_step_16_1",
      "deathmatch_step_16_2",
      "deathmatch_step_17_1",
      "deathmatch_step_17_2",
      "deathmatch_step_18_1",
      "deathmatch_step_18_2",
      "deathmatch_step_19_1",
      "deathmatch_step_19_2",
      "deathmatch_step_20_1",
      "deathmatch_step_20_2",
      "deathmatch_step_21_1",
      "deathmatch_step_21_2",
      "deathmatch_step_22_1",
      "deathmatch_step_22_2",
      "deathmatch_step_36_1",
      "deathmatch_step_36_2",
      "deathmatch_ambient_airloop",
      "deathmatch_ambient_birdsoutside",
      "deathmatch_ambient_ventil",
      "deathmatch_ambient_alarm2",
      "deathmatch_ambient_scifi1",
      "deathmatch_ambient_siren1",
      "deathmatch_ambient_marching1",
      "deathmatch_ambient_alarm1",
      "deathmatch_ambient_farfclub",
      "deathmatch_ambient_nearaclub",
      "deathmatch_ambient_inclub",
      "deathmatch_ambient_jb2",
      "deathmatch_ambient_fdoor1",
      "deathmatch_ambient_jb1",
      "deathmatch_ambient_jm1",
      "deathmatch_ambient_jmbath",
      "deathmatch_ambient_bdoor1",
      "deathmatch_ambient_crowd1",
      "deathmatch_ambient_400",
      "deathmatch_ambient_sobj1",
      "deathmatch_ambient_sobj2",
      "deathmatch_ambient_sobj3",
      "deathmatch_ambient_sobj4",
      "deathmatch_ambient_sobj5",
      "deathmatch_ambient_sobj6",
      "deathmatch_ambient_sobj7",
      "deathmatch_ambient_sobj8",
      "deathmatch_ambient_sobj9"
    ]
  }
}
=end Elten3AppInfo

require "json"
require_relative "lib/single_instance"
require_relative "lib/local_directories"
require_relative "lib/game_room_localization"
require_relative "lib/startup_update"
# Localization already needs this one startup read. Reuse it for notification
# preferences: callbacks/list rendering must not reopen the file on every notice.
game_room_boot_runtime = Programs.current_runtime if defined?(Programs) && Programs.respond_to?(:current_runtime)
game_room_boot_settings = game_room_boot_runtime.read_json("settings.json", default: {}) if game_room_boot_runtime
game_room_boot_settings = {} if game_room_boot_runtime && !game_room_boot_settings.is_a?(Hash)
GameRoomLocalization.boot(settings: game_room_boot_settings)
require_relative "lib/game_room_transport"
require_relative "lib/game_sync"
require_relative "lib/game_table_background"
require_relative "lib/game_room_server_tables"
require_relative "lib/game_room_availability"
require_relative "lib/game_room_user_registry"
require_relative "lib/game_statistics_service"
require_relative "lib/game_room_presence_store"
require_relative "lib/game_room_presence_collector"
require_relative "lib/game_room_presence_screen"
require_relative "lib/game_room_analytics_runtime"
require_relative "lib/sports_rankings/runtime"
require_relative "lib/darts/rankings/runtime"
require_relative "lib/mania_pisania/survival_rankings"
require_relative "lib/game_statistics_screen"
require_relative "lib/table_activity_repository"
require_relative "lib/recordings/runtime"
require_relative "lib/game_rules"
require_relative "lib/game_room_changelog"
require_relative "lib/game_room_screens"
require_relative "lib/quiz_contributions/controller"
require_relative "lib/quiz_reports"
require_relative "lib/game_option_editor"
require_relative "lib/audio_ball/settings"
require_relative "lib/deathmatch/settings"
require_relative "lib/deathmatch/map_editor/library"
require_relative "lib/darts/settings"
require_relative "lib/invitation_repository"
require_relative "lib/invitation_notifications"
require_relative "lib/game_room_notifications"
require_relative "lib/table_watch_runtime"
require_relative "lib/contact_filters_runtime"
require_relative "lib/invitation_receipts"
require_relative "lib/game_participants"
require_relative "lib/game_sounds"
require_relative "lib/game_room_preferences"
require_relative "lib/volume_settings"
require_relative "lib/background_music"
require_relative "lib/game_music_pack"
require_relative "lib/game_room_widget"
require_relative "lib/game_teams"
require_relative "lib/game_bots"
require_relative "lib/lobby_repository"
require_relative "lib/game_repository"
require_relative "lib/account_saved_games"
require_relative "lib/tournaments/hub"
require_relative "lib/tournaments/server_schema"
require_relative "lib/tournaments/server_coordination_runtime"
require_relative "lib/game_lifecycle"
require_relative "lib/room_presentation"
require_relative "lib/game_random"
require_relative "lib/hidden_submissions"
require_relative "lib/game_shortcuts"
require_relative "lib/game_surfaces"
require_relative "lib/game_layout"
require_relative "lib/game_simulation"
require_relative "lib/game_screen"
require_relative "lib/network_task"
require_relative "lib/use_cases/save_game"
require_relative "lib/use_cases/accept_invitation"
require_relative "lib/game_content"
require_relative "content/languages"
require_relative "content/monopoly_boards"
require_relative "content/quiz_general_en"
require_relative "content/quiz_general_ru"
require_relative "content/quiz_pl_wikidata"
require_relative "content/quiz_witcher_pl"
require_relative "content/quiz_harry_potter_pl"
require_relative "games/catalog"
require_relative "games/krowa_support/server_schema"
require_relative "lib/deathmatch/progression_runtime"

class EltenGameRoom < Program
  include GameRoomLocalDirectories::Entry
  include GameRoomRecordings::Runtime
  prepend GameRoomSingleInstance::EntryPoints
  include GameRoomStartupUpdate::Entry
  using GameRoomLocalization::Translations
  extend GameRoomTableWatchRuntime
  extend GameRoomContactFiltersRuntime
  extend GameRoomAnalyticsRuntime
  extend GameRoomDeathmatch::ProgressionRuntime
  extend GameRoomSportsRankings::Runtime
  extend GameRoomDartsRankings::Runtime
  GAME_ROOM_VERSION = "2.0.7".freeze
  GAME_ROOM_BUILD_ID = 291
  GAME_ROOM_CAPABILITIES = ["invitations", "live_sessions", "live_session_stack"].freeze
  LOBBY_ACTIVITY_POLL_INTERVAL = 5.0

  SERVER_TABLES = GameRoomGames::KrowaServerSchema::TABLES.merge(GameRoomStatistics::Schema::TABLES).merge(GameRoomPresence::Schema::TABLES).merge(GameRoomSportsRankings::Schema::TABLES).merge(GameRoomDartsRankings::Schema::TABLES).merge(GameRoomTyping::SurvivalRankings::TABLES).merge({
    GameRoomTableWatch::TABLE => GameRoomTableWatch::SCHEMA,
    "game_room_users" => {
      "visibility" => "public",
      "columns" => {
        "username" => "string:64",
        "version" => "string:32",
        "build_id" => "integer",
        "capabilities" => "string:256",
        "registered_at" => "integer"
      },
      "permissions" => ["select", "insert", "update"],
      "indexes" => [["username"], ["registered_at"]],
      "limits" => { "max_select_limit" => 1_000 }
    },
    "table_activity" => {
      "visibility" => "public",
      "columns" => {
        "table_id" => "integer",
        "kind" => "string:16",
        "actor" => "string:64",
        "table_owner" => "string:64",
        "game" => "string:32",
        "message" => "string:512",
        "created_at" => "integer"
      },
      "permissions" => ["select", "insert"],
      "indexes" => [["table_id", "created_at"], ["created_at"]],
      "limits" => { "max_select_limit" => 2_000 }
    }
  }).then { |tables| GameRoomTournaments::ServerSchema.merge(tables) }.freeze

  MAIN_OPTIONS = [
    _("Create a new table"),
    _("Join a table"),
    _("Saved games"),
    _("Tournaments"),
    _("Create your own quiz question sets"),
    _("Leaderboards"),
    _("Statistics"),
    _("Deathmatch map editor"),
    _("Settings"),
    _("Game rules"),
    _("README"),
    _("What's new")
  ].freeze

  extend GameRoomTournaments::ServerCoordinationRuntime

  GAME_REGISTRY = GameRoomGames::CATALOG

  DEFAULT_SETTINGS = GameRoomPreferences.defaults(GAME_REGISTRY.ids).freeze
  SETTINGS_SNAPSHOT_LOCK = Mutex.new

  server_app(
    uuid: "468f59c5-c9d7-47cd-80f1-1a6fbfd1aa80",
    tables: SERVER_TABLES,
    protected: true,
    notifications: true,
    max_public_resources_bytes: 16 * 1024 * 1024,
    max_private_resources_bytes_per_user: 16 * 1024 * 1024
  )

  def self.activate
    return if !respond_to?(:app_runtime) || app_runtime == nil || !respond_to?(:extension)
    return if @game_room_extension_registered == true

    program = new
    @statistics_extension = extension("game_room_main_tab") do |extension|
      extension.every("statistics_upload", seconds: 1, autorun: false, persistent: false, first: :after_interval) do |context|
        run_statistics_job(context.token)
      end
      extension.every("room_presence", seconds: 1, autorun: false, persistent: false, first: :after_interval) do |context|
        run_presence_job(context.token)
      end
      extension.every("sports_rankings_upload", seconds: 1, autorun: false, persistent: false, first: :after_interval) do |context|
        run_sports_rankings_job(context.token)
      end
      extension.every("darts_rankings_upload", seconds: 1, autorun: false, persistent: false, first: :after_interval) do |context|
        run_darts_rankings_job(context.token)
      end
      extension.every("table_voice_leave", seconds: 1, autorun: false, persistent: false, first: :after_interval) do |context|
        @table_voice_membership&.finish_departure unless context.token.cancelled?
      end
      extension.start { table_watch_start; start_tournament_coordination(program) }
      extension.tick(interval: 1.0) do
        contacts_tick
        table_watch_tick
        tournament_coordination_tick
        tournament_starts_tick
        InvitationResponseOutbox.tick_default
        analytics_tick
        sports_rankings_tick
        darts_rankings_tick
        tick_table_voice(program)
        recording_cache_cleanup.tick
        deathmatch_progression_tick
      end
      extension.stop do
        table_watch_stop
        contacts_stop
        stop_tournament_coordination
        stop_analytics
        stop_sports_rankings
        stop_darts_rankings
        stop_deathmatch_progression
      end
      extension.main_tab(
        "tables",
        label: _("Power Games"),
        visible: -> { normalized_settings["widget_enabled"] }
      ) do |context|
        current = context.current_control
        program.instance_variable_set(:@widget_host_scene, context.scene) if context.respond_to?(:scene)
        current.is_a?(GameRoomWidget::TableList) ? current : program.send(:build_widget_control)
      end
    end
    @game_room_extension_registered = true
  rescue StandardError => error
    Log.warning("ELTEN Game Room extension registration failed: #{error.class}: #{error.message}") if defined?(Log)
  end

  def self.normalized_settings
    @volume_settings&.snapshot || @normalized_settings || read_settings_snapshot { read_json("settings.json", default: DEFAULT_SETTINGS.dup) }
  end

  def self.read_settings_snapshot(reload: false)
    previous = @normalized_settings
    return @volume_settings&.snapshot || previous if previous && !reload
    # Do not publish an in-flight storage read over a more recent, confirmed
    # save from another game form. Never hold the publication lock during I/O.
    remember_settings(yield) { @normalized_settings.equal?(previous) }
  end

  def self.remember_settings(values)
    # Publish a complete, detached snapshot. A callback never waits for a save
    # or sees a partially edited hash; explicit reads/successful saves refresh it.
    normalized = GameRoomPreferences.normalize(values, GAME_REGISTRY.ids)
    snapshot = JSON.parse(JSON.generate(normalized), freeze: true)
    SETTINGS_SNAPSHOT_LOCK.synchronize do
      return @volume_settings&.snapshot || @normalized_settings if block_given? && !yield
      @normalized_settings = snapshot
      @volume_settings&.remember(snapshot)
      snapshot
    end
  end

  def self.volume_settings(program)
    @volume_settings ||= begin
      writer = GameRoomVolumeSettings.new(values: normalized_settings,
        runtime: (app_runtime if respond_to?(:app_runtime)), publish: method(:remember_settings),
        write: ->(patch, &edit) {
          program.update_json("settings.json", default: DEFAULT_SETTINGS.dup) do |state|
            GameRoomVolumeSettings.apply_changes!(state, patch)
            edit.call(state)
          end
        })
      manage(writer) if respond_to?(:manage)
      writer
    end
  end

  def self.background_music
    @background_music ||= GameRoomBackgroundMusic.new(settings: method(:normalized_settings),
      register: ->(music) { manage(music) }, downloaded_track: ->(id) { game_music_pack&.track(id) })
  end

  def self.game_music_pack
    return unless respond_to?(:data_path, true) && (!respond_to?(:app_runtime) || app_runtime)
    @game_music_pack ||= GameRoomMusicPack.new(data_path("game-music/#{GameRoomMusicPack::VERSION}"))
  end

  def background_music
    self.class.background_music
  end

  def self.map_notification(notification)
    GameRoomTableWatch::Timing.measure(:mapping) { map_game_room_notification(notification) }
  end

  def self.notification_lifecycle(notification)
    GameRoomNotifications.lifecycle(self, notification)
  end

  def self.game_room_notification_current?(notification)
    GameRoomNotifications.current?(self, notification)
  end

  def self.map_game_room_notification(notification)
    if notification.type.to_s==GameRoomTournaments::ServerCoordination::TYPE
      return notification.presentation(title:'',body:'',sound:nil).suppress_default!
    end
    return tournament_start_presentation(notification) if notification.type.to_s==GameRoomTournaments::TournamentStartNotice::TYPE
    return tournament_event_presentation(notification) if GameRoomTournaments::TournamentEventNotice::TYPES.value?(notification.type.to_s)
    if notification.type.to_s == GameRoomTournaments::ProposalNotice::TYPE
      return notification.presentation(title: _("Game invitation"), body: _("This match invitation is no longer available."), sound: nil).suppress_default!
    end
    if GameRoomInvitationReceipts::TYPES.include?(notification.type.to_s)
      return notification.presentation(title: "", body: "", sound: nil).suppress_default!
    end
    metadata = notification.metadata.to_h
    settings = normalized_settings
    contact_allowed = contact_notification_allowed?(notification, settings: settings)
    sound_name = notification.type.to_s == GameRoomTableWatch::TYPE ? "table_notice" : "notice"
    sound = nil
    if settings["invitation_sounds"] && contact_allowed == true
      # Managed playback reads the packaged asset directly from memory.
      sound = sound_name
    end
    presentation = case notification.type.to_s
    when GameRoomTableWatch::TYPE
      receiver = table_watch_receiver
      if receiver.visible?(notification)
        sound = nil if receiver.received?(notification)
        variant = GameRoomTableVariant.text(GAME_REGISTRY.build(metadata["game"]), metadata["variant"])
        title = [notification.sender, GAME_REGISTRY.name(metadata["game"]), variant].map { |text| GameRoomContent.utf8(text) }.reject(&:empty?).join(", ")
        notification.presentation(title: title, body: GameRoomContent.utf8(_("New table")),
          sound: sound, action: :open_new_table)
      else
        # suppress_default! stops delivery speech, not rows in the host's
        # notification list. Keep a readable fallback until our pruning runs.
        sound = nil
        notification.presentation(title: _("New table"),
          body: _("This table announcement has expired or is no longer available."), sound: nil).suppress_default!
      end
    when "game_room.invitation"
      variant = GameRoomTableVariant.text(GAME_REGISTRY.build(metadata["game"]), metadata["variant"])
      game_label = GAME_REGISTRY.name(metadata["game"]) || metadata["game_name"].to_s
      game_label = [game_label, variant].reject(&:empty?).join(", ")
      invitation_text = if metadata["tournament_match"] == true
        metadata["continuation"] == true ? _("%{sender} invites you to resume a tournament match (%{game}).") : _("%{sender} invites you to a tournament match (%{game}).")
      else
        metadata["continuation"] == true ? _("%{sender} invites you to resume %{table} (%{game}).") : _("%{sender} invites you to %{table} (%{game}).")
      end
      presentation = notification.presentation(
        title: _("Game invitation"),
        body: invitation_text % {
          sender: GameRoomInvitationIdentity.notification_sender(notification, metadata).to_s,
          table: metadata["table_name"].to_s,
          game: game_label
        },
        sound: sound,
        action: :open_invitation
      )
      presentation
    end
    presentation&.extend(GameRoomContacts::AwaitingContacts) if contact_allowed.nil?
    presentation&.suppress_default! if contact_allowed != true
    if presentation != nil && sound != nil
      presentation.extend(GameRoomUI::NotificationSound)
      presentation.game_room_notice_player = lambda do
        volume = GameRoomPreferences.sound_volume(normalized_settings, sound_name)
        GameRoomTableWatch::Timing.measure(:audio) { play_sound_from_asset(sound_name, volume: volume) } if volume > 0
      rescue StandardError => error
        Log.warning("ELTEN Game Room notification sound failed: #{error.class}: #{error.message}") if defined?(Log)
      end
    end
    presentation
  end

  def self.receive_invitation_receipt(notification)
    GameRoomInvitationReceipts.enqueue(self, notification)
  end

  def self.notification_received(notification, _presentation = nil, deferred: false)
    if notification.type.to_s==GameRoomTournaments::ServerCoordination::TYPE
      receive_tournament_change(notification) unless deferred
      _presentation&.suppress_default!
      return
    end
    if notification.type.to_s==GameRoomTournaments::TournamentStartNotice::TYPE
      receive_tournament_start(notification) unless deferred
      return
    end
    if GameRoomTournaments::TournamentEventNotice::TYPES.value?(notification.type.to_s)
      receive_tournament_event(notification) unless deferred
      return
    end

    receive_invitation_receipt(notification) if GameRoomInvitationReceipts::TYPES.include?(notification.type.to_s)
    return unless contact_notification_received(notification, _presentation, deferred: deferred)
    if notification.type.to_s == GameRoomTableWatch::TYPE
      received = GameRoomTableWatch::Timing.measure(:receipt) { table_watch_receiver.receive(notification) }
      _presentation&.suppress_default! unless received
    end
  end

  def program_main
    background_music.enter
    initialize_services
    show_update_changelog
    check_server_table_access
    record_statistics_visit
    current = run_network_task(_("Checking your current table")) do
      @transport.start
      register_game_room_user
      row = @lobby.current_table_for(Session.name)
      establish_table_transport(row, bootstrap: true) if row != nil
      row
    end
    play_game_sound("connect") if current != nil
    run_program_interface(current)
  ensure
    background_music.leave
  end

  def notification_action(action, notification)
    if %w[open_tournament_matches open_tournament_standings open_tournament_phase_standings open_tournament_registration open_tournament_partner].include?(action.to_s)
      return open_tournament_notification(action.to_s,notification)
    end
    return open_new_table_notification(notification) if action.to_s == "open_new_table"
    return false if action.to_s.to_sym != :open_invitation
    tournament = notification.metadata.is_a?(Hash) && notification.metadata["tournament_match"] == true
    visible = -> { self.class.invitation_sender_allowed?(notification.sender, tournament_match: tournament) }
    return true unless visible.call

    invitation_user = Session.name.to_s.dup.freeze
    initialize_services
    check_server_table_access(announce: !tournament)
    record_statistics_visit
    return true if tournament && !server_feature_available?(:tournaments)
    connected = run_network_task(_("Connecting to Elten")) { @transport.start }
    return true unless connected
    return true unless invitation_user.casecmp?(Session.name.to_s)
    return true unless visible.call
    invitation_reference = GameRoomInvitationIdentity.notification_reference(notification, recipient: invitation_user)
    return true unless invitation_reference
    expiry = GameRoomNotificationTime.expires_at(notification)
    # Older notifications did not carry an expiry. Their actual invitation
    # still needs the authoritative lookup below, not a false "expired".
    if expiry > 0 && expiry <= GameRoomClock.now.to_i
      revoke_invitation_notification(invitation_reference, notification_id: notification.id)
      alert(_("This invitation has expired."))
      return true
    end
    row = nil
    @invitation_notifications.with_opened(notification) do
      choices = load_pending_invitations
      return true if choices == nil
      return true unless invitation_user.casecmp?(Session.name.to_s)
      return true unless visible.call

      selected = GameRoomInvitationIdentity.unique(choices, invitation_reference) { |choice| choice[:invitation] }
      if selected == nil
        revoke_invitation_notification(invitation_reference, notification_id: notification.id)
        alert(_("This table is no longer available."))
        return true
      end

      case select_notification_invitation_action
      when :accept
        row = accept_pending_invitation(selected[:invitation], notification_id: notification.id)
      when :reject
        reject_pending_invitation(selected[:invitation], notification_id: notification.id)
      end
    end
    run_program_interface(row) if row != nil
    true
  end

  # Native UI delivers callbacks; an active form only services local work.
  def maintain_game_room_scene
    @transport&.maintain_pending_work
  end

  private

  def record_statistics_visit
    self.class.statistics_service&.visit
  rescue StandardError
    nil
  end

  def record_statistics_start(session, game, service: self.class.statistics_service)
    return unless self.class.analytics_enabled?
    service&.started(session: session, game_id: game.id)
  rescue StandardError => error
    log_statistics_failure("Statistics start recording failed: #{error.class}")
  end

  def statistics_observer_for(game, service: self.class.statistics_service, viewer: Session.name.to_s.dup.freeze, ranking_login: nil)
    # The general service is captured before a room read. Never attach a
    # newly logged-in account's ranking services to that earlier snapshot.
    current = !ranking_login || ranking_login.call
    darts_rankings = self.class.darts_rankings_service if current && game.id == 'darts'
    return nil unless darts_rankings || self.class.analytics_enabled?
    rankings = self.class.sports_rankings_service if current && self.class.analytics_enabled? && game.respond_to?(:sports_ranking_result)
    return nil unless darts_rankings || rankings || service
    lambda do |session, replay|
      darts_rankings&.observe(session: session, replay: replay, viewer: viewer,
        publish: darts_preferences['public_rankings'])
      next unless self.class.analytics_enabled?
      rankings&.observe(game: game, session: session, replay: replay)
      next unless service
      participants = session.fetch("__players", [])
      if replay && game.eliminated_from_game?(replay, viewer)
        participants = participants.reject { |player| GameRoomParticipants.same?(player, viewer) }
      end
      service.observe(session: session, replay: replay, game_id: game.id,
        viewer: viewer, participants: participants)
    rescue StandardError => error
      log_statistics_failure("Statistics observation failed: #{error.class}")
    end
  end

  def log_statistics_failure(message)
    Log.warning(message) if defined?(Log)
  rescue StandardError
    nil
  end

  def register_room_presence
    collector = self.class.room_presence_collector
    return unless collector
    endpoint = live_sessions
    return if @presence_source_endpoint.equal?(endpoint) && @presence_source_collector.equal?(collector)
    @presence_source_registration&.close
    user, transport = Session.name.to_s.dup.freeze, @transport
    registration = collector.register do |token|
      next [] if endpoint.closed?
      raise IOError, "Room presence endpoint belongs to another account" unless GameRoomParticipants.same?(endpoint.user, user)
      endpoint.sessions.filter_map do |session|
        token&.raise_if_cancelled!
        next if session.closed?
        metadata = session.metadata.to_h
        next unless metadata["kind"] == GameRoomLiveSessionStore::KIND && GameRoomPresence::Identity.valid?(metadata["statistics_room_id"])
        next unless transport.active_membership?(metadata["table_id"])
        snapshot = transport.room_snapshot(metadata["table_id"], force: true, read_only: true, timeout: 5, cancellation_token: token)
        raise IOError, "Room presence snapshot is unavailable" if !snapshot && !session.closed?
        LobbyRepository::TableSnapshot.new(**snapshot) if snapshot
      end
    end
    manage(registration)
    transport.presence_listener = registration
    @presence_source_registration, @presence_source_endpoint, @presence_source_collector = registration, endpoint, collector
  rescue StandardError => error
    registration&.close
    log_statistics_failure("Room presence registration failed: #{error.class}")
  end

  def initialize_services
    prepare_local_directories
    @transport ||= GameRoomTransport.new(self)
    @server_tables ||= GameRoomServerTables.new(self)
    @game_room_users ||= GameRoomUserRegistry.new(server_tables: @server_tables)
    @table_activity ||= TableActivityRepository.new(server_tables: @server_tables, transport: @transport)
    @lobby ||= LobbyRepository.new(
      self,
      transport: @transport,
      server_tables: @server_tables,
      activity_repository: @table_activity
    )
    @games ||= GameRepository.new(self, transport: @transport, server_tables: @server_tables)
    @invitations ||= InvitationRepository.new(transport: @transport,
      sender_allowed: ->(sender, table) { self.class.invitation_sender_allowed?(sender,
        tournament_match: table["tournament_match"].is_a?(Hash)) }, notification_source: ->(recipient, now) {
      @invitation_notifications.pending(recipient: recipient, now: now)
    }, response_sender: ->(invitation, response) {
      deliver_invitation_response(invitation, response)
    })
    @invitation_notifications ||= InvitationNotifications.new(
      client: EltenLink::Client.new,
      app_uuid: self.class.server_app_uuid
    )
    register_room_presence
  end

  def check_server_table_access(announce: true)
    @announced_table_access_state = nil
    # Reset before entering Tasks.run: cancelling before the worker starts must
    # not retain access from an earlier invocation on this same instance.
    @server_tables.reset_access!
    self.class.server_table_access = @server_tables
    available = run_network_task(_("Checking server table access"), silent: true, announce_access: announce) do
      @server_tables.check_access(username: Session.name)
    end
    # initialize_services may have run while a previous entry's refusal was
    # still in effect. Reuse an existing source, or bind it after recovery.
    register_room_presence if available && @transport
    available
  end

  def announce_server_table_access
    return if @server_tables&.access_state == :unchecked
    state = [@server_tables&.access_state, $developer_mode == true]
    return if @announced_table_access_state == state

    @announced_table_access_state = state
    message = GameRoomAvailability.startup(tables: @server_tables)
    alert(message) if message
  end

  def invitation_sending_available?
    server_feature_available?(:invitations)
  end

  def server_feature_unavailable_message(feature)
    GameRoomAvailability.unavailable(feature, tables: current_server_tables)
  end
  public :server_feature_unavailable_message

  def server_feature_available?(feature)
    check_server_table_access(announce: false) if current_server_tables&.access_state == :unchecked
    message = server_feature_unavailable_message(feature)
    return true unless message
    alert(message)
    false
  end

  def announce_table_server_availability(row)
    game = game_definition(row['game'])
    message = GameRoomAvailability.table(tables: current_server_tables, ranked: game&.supports_leaderboards?)
    alert(message) if message
  end

  def current_server_tables
    self.class.server_table_access || @server_tables
  end

  def run_program_interface(initial_table = nil)
    background_music.enter
    @lobby_activity_entries = []
    reset_lobby_activity_cursor
    current = initial_table
    loop do
      switched = catch(:game_room_table_switch) do
        show_table_screen(current) if current != nil
        show_main_menu
        return
      end
      current = switched
    end
  ensure
    background_music.leave
  end

  def show_main_menu
    offer_game_music
    @last_seen_lobby_activity_id = nil
    @last_lobby_activity_poll_at = nil
    selected_index = 0
    loop do
      history_items = load_lobby_history
      runtime = Programs.current_runtime if defined?(Programs) && Programs.respond_to?(:current_runtime)
      @lobby_activity_work = GameRoomBackground::Work.new(runtime: runtime)
      begin
        result = GameRoomScreens::MainMenu.new(
          program: self,
          options: MAIN_OPTIONS,
          history_items: history_items,
          index: selected_index,
          invitations: true,
          refresh: (@server_tables.available? ? ->(form, history) { poll_lobby_activity(form, history) } : nil)
        ).wait
      ensure
        @lobby_activity_work.close
        @lobby_activity_work = nil
      end
      selected_index = result.index
      case result.action
      when :open
        open_main_option(selected_index)
        reset_lobby_activity_cursor
      when :exit
        return if confirm(_("Do you want to exit Power Games?"))
      when :invitations
        switch_to_invited_table
        reset_lobby_activity_cursor
      when :room_activity
        show_room_activity
      when :reject_invitation
        show_pending_invitations(mode: :reject)
        reset_lobby_activity_cursor
      when :refresh
        next
      end
    end
  end

  def load_lobby_history
    return [] if !@server_tables.available?

    @lobby_activity_entries.to_a.map do |entry|
      @table_activity.text_for(entry, game_name: ->(id) { game_name(id) }, global: true)
    end.compact
  end

  def capture_lobby_activity(entries)
    newest_id, new_entries = TableActivityRepository.after_cursor(entries, @last_seen_lobby_activity_id)
    if new_entries.empty?
      @last_seen_lobby_activity_id = newest_id
      return
    end

    @lobby_activity_entries ||= []
    known_ids = @lobby_activity_entries.each_with_object({}) do |entry, result|
      result[entry.id.to_i] = true
    end
    new_entries.each do |entry|
      @lobby_activity_entries << entry if !known_ids.key?(entry.id.to_i)
    end
    @lobby_activity_entries.sort_by!(&:id)
    @lobby_activity_entries = @lobby_activity_entries.last(TableActivityRepository::GLOBAL_LIMIT)

    settings = game_room_settings
    new_entries.each do |entry|
      next if GameRoomParticipants.same?(entry.actor, Session.name)
      next if !lobby_announcement_enabled?(entry.kind, entry.game, settings)
      # For subscribed games the notification owns the creation announcement.
      # The lobby history still contains the event, but does not speak it twice.
      next if entry.kind.to_s == "created" && self.class.table_watch_receiver.games.to_a.include?(entry.game.to_s)

      text = @table_activity.text_for(entry, game_name: ->(id) { game_name(id) }, global: true)
      speak(text, stop: false, break_sequence: false) if !text.to_s.empty?
    end
    @last_seen_lobby_activity_id = newest_id
  end

  def poll_lobby_activity(form, history)
    work = @lobby_activity_work
    return false if !@server_tables.available? || !work || work.closed?

    if (result = work.take)
      batch, error = result
      @last_lobby_activity_poll_at = monotonic_time
      if error
        Log.warning("Game Room lobby history could not be loaded: #{error.class}") if defined?(Log)
      elsif batch
        entries, through = batch
        capture_lobby_activity(entries)
        @last_seen_lobby_activity_id = [@last_seen_lobby_activity_id, through.to_i].max
        history.replace_entries(load_lobby_history)
      end
    end
    return false if work.busy?

    now = monotonic_time
    if @last_lobby_activity_poll_at != nil && now - @last_lobby_activity_poll_at < LOBBY_ACTIVITY_POLL_INTERVAL
      return false
    end

    seen = @last_seen_lobby_activity_id
    repository = @table_activity
    GameRoomBackground.admit(work) do
      if seen == nil || repository.latest_global_id.to_i > seen.to_i
        through = nil
        entries = repository.global_entries { |last| through = last }
        [entries, through] if entries
      end
    end
    false
  end

  def reset_lobby_activity_cursor
    @last_seen_lobby_activity_id = nil
    @last_lobby_activity_poll_at = nil
  end

  def monotonic_time
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  rescue Exception
    Time.now.to_f
  end

  def lobby_announcement_enabled?(kind, game_id, settings)
    GameRoomPreferences.lobby_announcement_enabled?(settings, kind, game_id)
  end

  def open_main_option(index)
    case index.to_i
    when 0
      show_create_table
    when 1
      show_join_table
    when 2
      show_saved_games
    when 3
      show_tournaments
    when 4
      show_question_creator
    when 5
      show_leaderboards
    when 6
      show_statistics
    when 7
      show_deathmatch_map_editor
    when 8
      show_settings
    when 9
      show_rules_library
    when 10
      show_readme
    when 11
      show_changelog
    end
  end

  def show_tournaments(mine: false,reference:nil,initial_action:nil,initial_phase_id:nil)
    return unless server_feature_available?(:tournaments)
    begin
      self.class.refresh_tournament_deadlines
      GameRoomTournaments::Hub.new(program: self, registry: GAME_REGISTRY,
        user: -> { Session.name }, alert: ->(message) { alert(message) },
        confirm: ->(message) { confirm(message) },mine:mine,reference:reference,initial_action:initial_action,initial_phase_id:initial_phase_id).run
    ensure
      self.class.refresh_tournament_deadlines
    end
  end

  def open_tournament_notification(action,notification)
    expected={'open_tournament_matches'=>GameRoomTournaments::TournamentStartNotice::TYPE,
      'open_tournament_standings'=>GameRoomTournaments::TournamentEventNotice::TYPES['finished'],
      'open_tournament_phase_standings'=>GameRoomTournaments::TournamentEventNotice::TYPES['phase_finished'],
      'open_tournament_registration'=>GameRoomTournaments::TournamentEventNotice::TYPES['registration'],
      'open_tournament_partner'=>GameRoomTournaments::TournamentEventNotice::TYPES['partnership']}
    return false unless notification.type.to_s==expected[action] && notification.app_uuid.to_s.downcase==self.class.server_app_uuid.to_s.downcase
    parser=action=='open_tournament_matches' ? GameRoomTournaments::TournamentStartNotice : GameRoomTournaments::TournamentEventNotice
    metadata=parser.metadata(notification.metadata.to_h)
    return false unless metadata['recipient']==Session.name.to_s.downcase &&
      (action=='open_tournament_partner' || metadata['publication_ref']['author']==notification.sender.to_s.downcase) &&
      metadata['backend_identity']=="elten-tournaments:#{self.class.server_app_uuid}"
    initialize_services
    check_server_table_access(announce: false)
    record_statistics_visit
    return true unless server_feature_available?(:tournaments)
    if action=='open_tournament_partner'
      service=self.class.instance_variable_get(:@tournament_event_services)&.fetch('partnership')
      raise GameRoomTournaments::ProposalNotice::Stale,'Partnership notices unavailable' unless service
      EltenAPI::Tasks.run(title:_("Tournament partnership"),ui: :none,cancellable:false) do
        service.inspect(metadata:metadata,sender:notification.sender)
      end
    end
    # Opening only selects a freshly loaded public view. Join/Play still have
    # their normal explicit confirmation and fresh authorization.
    show_tournaments(reference:metadata['publication_ref'],initial_action:{
      'open_tournament_matches'=>:overview,'open_tournament_standings'=>:results,'open_tournament_phase_standings'=>:results,
      'open_tournament_partner'=>:partner}[action],
      initial_phase_id:metadata['phase_id'])
    true
  rescue GameRoomTournaments::Publication::Invalid,GameRoomTournaments::ProposalNotice::Stale
    alert(_("This tournament notification is no longer available."))
    true
  end

  def show_my_tournaments
    was_showing=@showing_my_tournaments
    if was_showing
      layout=@table_network_view && @table_network_view[:layout]
      active=$activecontrols.to_a.reverse.find{|control|control.is_a?(GameRoomUI::Form)}
      return unless layout && active.equal?(layout.form)
    end
    @showing_my_tournaments=true
    begin
      initialize_services
      show_tournaments(mine:true)
    ensure
      @showing_my_tournaments=was_showing
    end
  end

  def open_tournaments_from_widget
    show_my_tournaments
  end

  def open_tournament_browser_from_widget
    initialize_services
    show_tournaments
  end

  def ordinary_tournament_service(publication, worker: false)
    @ordinary_tournament_services ||= {}
    reference={'author'=>publication['__insertion_user'],'publication_key'=>publication['publication_key']}
    key=JSON.generate(reference.merge('author'=>reference['author'].downcase))
    @ordinary_tournament_services[key] ||= begin
      workspace=GameRoomTournaments::ServerWorkspace.new(program:self,registry:GAME_REGISTRY,
        user:-> {Session.name},alert:->(message){alert(message)},backend_uuid:self.class.server_app_uuid)
      method=worker ? :ordinary_service_on_worker : :ordinary_service
      workspace.public_send(method,publication_ref:reference,lobby:@lobby,games:@games,transport:@transport)
    end
  end

  def open_ordinary_tournament_match(publication, match)
    sender=Session.name.to_s
    service=ordinary_tournament_service(publication)
    return unless service
    row=run_network_task(_("Creating tournament table"),ui: :none) {service.open_match(match_id:match['match_id'],leg:match['leg'])}
    return unless row && Session.name.to_s.casecmp?(sender)
    activate_table_transport(row)
    visit=@transport.membership_token(row)
    current=-> { visit && Session.name.to_s.casecmp?(sender) && @transport.membership_token(row).equal?(visit) }
    return unless current.call
    unconfirmed=run_network_task(_("Sending invitation"),ui: :none,with_cancellation:true) do |token|
      invite_tournament_match_players(row,service,current,token)
    end
    return unless current.call
    alert(_("Match invitations not confirmed: %{players}.") % {players:unconfirmed.join(', ')}) if unconfirmed && !unconfirmed.empty?
    # Ordinary invitations announce the table. Its creation changes neither
    # the schedule nor standings; do not make every participant reread them.
    show_table_screen(row)
  rescue GameRoomTournaments::OrdinaryMatchService::Blocked => error
    message=case error.code
    when :waiting_for_match_creator then _("Another player is creating this match's table. Accept their invitation or try again shortly.")
    when :closed_match_needs_recovery then _("This match was started or its state is uncertain, so it cannot be started again. Use 'Check pending changes' in the tournament list to check any unconfirmed operation.")
    when :already_at_another_table then _("Leave your current table before opening another tournament match.")
    when :unsupported_match_players then _("This match has unsupported player counts or team assignments for the selected game.")
    when :private_game_not_supported then _("This game variant requires a private table and is not supported by this server test.")
    when :creation_unconfirmed then _("Table creation is not confirmed. Check Operations; the table will not be created again automatically.")
    when :knockout_series_requires_local_test then _("First-to-wins knockout series currently run only in the local tournament test. The ordinary-table server trial cannot play subsequent games yet.")
    else _("Tournament table operation blocked: %{reason}")%{reason:error.code}
    end
    alert(message)
  rescue GameRoomTournaments::Publication::Invalid, GameRoomTournaments::OperationJournal::Error, GameRoomTournaments::ServerPlanArchive::Unconfirmed,
      GameRoomTournaments::ServerPlanArchive::ContextChanged => error
    message = tournament_match_time_notice(error.code) if error.is_a?(GameRoomTournaments::Publication::Invalid)
    alert(message || _("Tournament table or result not confirmed. Check Operations before trying again."))
  end

  private def invite_tournament_match_players(row, service, current, token)
    here=@lobby.snapshot_for(row)&.members.to_a.map(&:downcase)
    service.invitation_players(row).each_with_object([]) do |person, failed|
      token&.raise_if_cancelled!
      break unless current.call
      next if here.include?(person.downcase)
      begin
        failed << person unless deliver_table_invitation(row,person)
      rescue StandardError => error
        raise unless GameRoomNetworkErrors.expected?(error) && !GameRoomNetworkErrors.cancelled?(error)
        failed << person
      end
    end
  end

  def tournament_match_time_notice(code)
    case code
    when :deadline_passed then _("The tournament deadline has passed. New matches cannot be started; games already in progress may finish.")
    when :outside_window then _("New matches can only start during the tournament's playing hours.")
    when :tournament_not_started then _("The tournament has not started yet.")
    end
  end

  def award_ordinary_tournament_forfeit(publication,match,loser,schedule_id,names:{},game_id:nil,options:{})
    service=ordinary_tournament_service(publication)
    return unless service
    decision = if loser
      {loser: loser}
    else
      game = GAME_REGISTRY.build(game_id)
      units = match['unit_ids'] || match['players']
      GameRoomTournaments::ServerForfeitScreen.new(program:self,names:names,units:units,
        policy:game.tournament_small_point_policy(options:options)).run
    end
    return unless decision
    loop do
      preview=run_network_task(_("Award forfeit"),ui: :none) do
        service.forfeit_preview(match_id:match['match_id'],leg:match['leg'],expected_schedule_id:schedule_id,**decision)
      end
      return unless preview && GameRoomTournaments::ServerForfeitScreen::Confirmation.new(program:self,preview:preview,names:names).run
      begin
        return run_network_task(_("Award forfeit"),ui: :none) {service.confirm_forfeit(preview:preview)}
      rescue GameRoomTournaments::OrdinaryMatchService::Blocked=>error
        raise unless error.code==:forfeit_preview_changed
        alert(_("The match changed. Review the updated consequences before confirming again."))
      end
    end
  rescue GameRoomTournaments::OrdinaryMatchService::Blocked => error
    message=case error.code
    when :match_in_progress then _("This match is still being played. A manual forfeit cannot interrupt it.")
    when :tournament_continuation_unsupported then _("This game does not yet support removing a participant from a tournament match in progress. No result was recorded.")
    when :tournament_checkpoint_unsupported then _("The scores from a completed round are unavailable. No forfeit was recorded.")
    when :game_state_unavailable then _("The current game history is unavailable. Join the table as an observer and try again. No forfeit was recorded.")
    when :result_already_recorded then _("This match has already been resolved.")
    else _("Tournament table operation blocked: %{reason}")%{reason:error.code}
    end
    alert(message)
  rescue GameRoomTournaments::Publication::Invalid, GameRoomTournaments::OperationJournal::Error, GameRoomTournaments::ServerPlanArchive::Unconfirmed,
      GameRoomTournaments::ServerPlanArchive::ContextChanged, IOError, SystemCallError
    alert(_("Tournament table or result not confirmed. Check Operations before trying again."))
  end

  def ordinary_tournament_overview(publication, workspace:, context:, lease:, match_controls:)
    reference={'author'=>publication['__insertion_user'],'publication_key'=>publication['publication_key']}
    key=JSON.generate(reference.merge('author'=>reference['author'].downcase))
    service=@ordinary_tournament_services && @ordinary_tournament_services[key]
    error=service&.take_error
    raise error if error
    workspace.schedule_overview(publication_ref:reference,context:context,lease:lease,
      games:@games,transport:@transport,
      include_match_status:match_controls && reference['author'].to_s.downcase==Session.name.to_s.downcase)
  rescue GameRoomTournaments::OrdinaryMatchService::Blocked => error
    alert(_("Tournament table operation blocked: %{reason}")%{reason:error.code})
    nil
  rescue *(GameRoomTournaments::ServerWorkspace::ERRORS + (defined?(EltenLink::Error) ? [EltenLink::Error] : []))
    alert(_("Tournament table or result not confirmed. Check Operations before trying again."))
    nil
  end

  def reconcile_ordinary_tournament_operation(record)
    document=GameRoomTournaments::StrictJson.parse(record['values']['document_json'],max_nesting:12)
    reference=document.fetch('publication_ref')
    key=JSON.generate(reference)
    service=@ordinary_tournament_services && @ordinary_tournament_services[key]
    unless service
      workspace=GameRoomTournaments::ServerWorkspace.new(program:self,registry:GAME_REGISTRY,user:-> {Session.name},alert:->(message){alert(message)},backend_uuid:self.class.server_app_uuid)
      service=workspace.ordinary_service_on_worker(publication_ref:reference,lobby:@lobby,games:@games,transport:@transport)
      @ordinary_tournament_services ||= {}
      @ordinary_tournament_services[key]=service
    end
    service.reconcile(record['id'])
  end

  def attach_tournament_table_on_worker(row, presentation_only: false)
    return true unless row && row['tournament_match']
    begin
      marker=GameRoomTournamentMarker.copy(row['tournament_match'])
    rescue GameRoomTournamentMarker::Invalid => error
      raise GameRoomNetworkErrors::GamePaused,error.message
    end
    reference=marker.fetch('publication_ref')
    service=ordinary_tournament_service({'__insertion_user'=>reference['author'],'publication_key'=>reference['publication_key']},worker:true)
    raise GameRoomTournaments::OrdinaryMatchService::Blocked,:match_service_unavailable unless service
    return true if presentation_only && service.attached_table?(row)
    service.attach_table(row)
  rescue GameRoomTournaments::OrdinaryMatchService::Blocked, GameRoomTournaments::Publication::Invalid,
      GameRoomTournaments::OperationJournal::Error, GameRoomTournaments::ServerPlanArchive::Unconfirmed,
      GameRoomTournaments::ServerPlanArchive::ContextChanged => error
    # A stale invitation must not close the current room or enter an unbound
    # tournament table. Keep this inside the ordinary network-task boundary.
    raise GameRoomNetworkErrors::GamePaused, "Tournament entry: #{error.message}"
  end

  def tournament_completion_observer(table)
    ->(session,replay,events) do
      @ordinary_tournament_services&.values&.each{|service|service&.observe(table,session,replay,events)}
    end
  end

  def record_tournament_ranking(candidate, match, receipt, players, finished_at)
    return unless self.class.analytics_enabled?
    game = game_definition(candidate.fetch('game_id'))
    return unless game&.respond_to?(:sports_ranking_result)
    self.class.sports_rankings_service&.observe_tournament(game: game, candidate: candidate, match: match,
      receipt: receipt, players: players, finished_at: finished_at)
  rescue StandardError => error
    log_statistics_failure("Sports result recording failed: #{error.class}")
  end

  public :open_ordinary_tournament_match, :ordinary_tournament_overview, :reconcile_ordinary_tournament_operation, :award_ordinary_tournament_forfeit

  def game_local_services
    {server_tables: current_server_tables, transport: @transport,
      tournament_presence: ->(table, session, replay, events, decisive:) do
        @ordinary_tournament_services&.values&.filter_map do |service|
          service&.presence_context(table, session, replay, events, decisive: decisive)
        end&.first
      rescue GameRoomTournaments::OrdinaryMatchService::Blocked, GameRoomTournaments::Publication::Invalid => error
        raise GameRoomNetworkErrors::GamePaused, "Tournament presence: #{error.message}"
      end}
  end

  def show_deathmatch_map_editor
    GameRoomDeathmatch::MapEditor::Library.new(self).wait
  end

  def show_question_creator
    GameRoomQuizContributions::Controller.new(self).creator
  end

  def show_leaderboards
    return unless server_feature_available?(:rankings)
    ids = GAME_REGISTRY.ids.select { |id| game_definition(id).supports_leaderboards? }
    selected = select_game(_("Leaderboards"), ids)
    return if selected == nil
    client = game_definition(selected).build_leaderboard_client(self, **game_local_services)
    client&.run
  ensure
    client&.close
  end

  def show_room_activity
    return unless server_feature_available?(:room_activity)
    valid = GameRoomUI.login_scope(self)
    GameRoomPresenceScreen.new(program: self, valid: valid,
      reader: ->(token) { read_room_activity(token, valid) },
      unavailable: -> { server_feature_unavailable_message(:room_activity) }).run
  end

  def read_room_activity(token, valid)
    return unless valid.call && self.class.analytics_enabled?
    collector = self.class.room_presence_collector
    return unless collector
    GameRoomClock.synchronize
    token.raise_if_cancelled!
    collector.store.report(cancellation_token: token) if valid.call && self.class.analytics_enabled?
  end

  def show_statistics
    return unless server_feature_available?(:statistics)
    GameRoomStatisticsMenu.new(program: self, registry: GAME_REGISTRY,
      general: method(:show_general_statistics)).run
  end

  def show_general_statistics
    return unless server_feature_available?(:statistics)
    service = self.class.statistics_service
    GameRoomStatisticsScreen.new(
      program: self,
      registry: GAME_REGISTRY,
      valid: GameRoomUI.login_scope(self),
      unavailable: -> { server_feature_unavailable_message(:statistics) },
      reader: ->(period, token) { service&.store&.report(period, cancellation_token: token, reuse_snapshot: true) if self.class.analytics_enabled? },
      years_reader: ->(token) { service&.store&.years(today: GameRoomStatistics::Periods.today, cancellation_token: token) if self.class.analytics_enabled? }
    ).run
  end

  class TableJoinRejected < StandardError; end

  def table_join_error(table, user)
    game = game_definition(table["game"])
    game&.table_join_error(game.options_from_json(table["game_options"]),
      viewer: user, owner: @lobby.owner_of(table))
  end

  def game_join_allowed?(table)
    return false if table['tournament_match'] && !server_feature_available?(:tournaments)
    error = table_join_error(table, Session.name)
    alert(error) if error
    error == nil
  end

  def apply_game_join_role(table)
    allowed = invitation_account_guard
    return nil unless allowed.call
    user = Session.name.to_s.dup
    if table['tournament_match']
      reference=table['tournament_match'].fetch('publication_ref')
      key=JSON.generate(reference.merge('author'=>reference.fetch('author').downcase))
      service=@ordinary_tournament_services && @ordinary_tournament_services[key]
      raise GameRoomTournaments::OrdinaryMatchService::Blocked,:wrong_match_binding unless service
      if service.observer_on_join?(table)
        return nil unless allowed.call
        snapshot=@lobby.snapshot_for(table)
        return nil unless allowed.call
        return snapshot if snapshot&.observer?(user)
        snapshot=@lobby.set_observer(table,user,true)
        return nil unless allowed.call
        raise GameRoomNetworkErrors::GamePaused,'Tournament observer role was not confirmed' unless snapshot&.observer?(user)
        return snapshot
      end
    end
    return nil unless allowed.call
    game = game_definition(table["game"])
    if game && game.join_as_observer?(game.options_from_json(table["game_options"]),
        viewer: user, owner: @lobby.owner_of(table))
      return nil unless allowed.call
      @lobby.set_observer(table, user, true)
    end
  rescue GameRoomTournaments::OrdinaryMatchService::Blocked => error
    raise GameRoomNetworkErrors::GamePaused, "Tournament entry: #{error.message}"
  end

  def show_update_changelog
    return if !respond_to?(:read_json, true) || !respond_to?(:update_json, true)

    entries = GameRoomChangelog.pending_entries(
      last_seen_changelog_build,
      GAME_ROOM_BUILD_ID
    )
    return if entries.empty?

    show_changelog_entries(entries)
    remember_changelog_build
  end

  def show_readme
    begin
      relative = GameRoomReadmeView.path
      path = asset_path(relative)
      raise Errno::ENOENT, relative if path == nil
      text = File.binread(path)
    rescue SystemCallError, IOError => error
      Log.warning("Power Games README could not be read: #{error.class}: #{error.message}") if defined?(Log)
      alert(_("Could not open the README."))
      return
    end
    GameRoomScreens::Readme.new(text, program: self).wait
  end

  def show_changelog
    entries = GameRoomChangelog.available_entries(GAME_ROOM_BUILD_ID)
    return if entries.empty?

    show_changelog_entries(entries)
    remember_changelog_build
  end

  def show_changelog_entries(entries)
    text = GameRoomChangelog.markdown(entries, translator: ->(text) { _(text) })
    GameRoomScreens::Changelog.new(text, program: self).wait
  end

  def last_seen_changelog_build
    state = read_json(GameRoomChangelog::STORAGE_FILE, default: {})
    value = state.is_a?(Hash) ? state[GameRoomChangelog::LAST_SEEN_BUILD_KEY] : nil
    return nil if value == nil

    Integer(value)
  rescue StandardError => error
    Log.warning("ELTEN Game Room changelog state could not be read: #{error.class}: #{error.message}") if defined?(Log)
    nil
  end

  def remember_changelog_build
    update_json(GameRoomChangelog::STORAGE_FILE, default: {}) do |state|
      raise TypeError, "invalid changelog state" if !state.is_a?(Hash)

      previous = begin
        Integer(state[GameRoomChangelog::LAST_SEEN_BUILD_KEY])
      rescue StandardError
        0
      end
      state[GameRoomChangelog::LAST_SEEN_BUILD_KEY] = [previous, GAME_ROOM_BUILD_ID].max
    end
  rescue StandardError => error
    Log.warning("ELTEN Game Room changelog state could not be saved: #{error.class}: #{error.message}") if defined?(Log)
  end

  def show_rules_library
    game_id = select_game(_("Game rules"), GAME_REGISTRY.ids, descriptions: true)
    return if game_id == nil

    show_game_rules(game_definition(game_id))
  end

  def show_game_rules(game, options: nil)
    if game == nil
      alert(_("Rules for this game are not available in this version of Power Games."))
      return
    end

    GameRoomScreens::GameRules.new(game.rule_book(options: options), program: self,
      audio_tutorial: game.audio_tutorial_entries).wait
  end

  def show_create_table
    game_id = select_game(_("Create a new table"), GAME_REGISTRY.ids, descriptions: true)
    return if game_id == nil

    game = game_definition(game_id)
    configuration = configure_game_options(game, creating_table: true)
    return if configuration == nil

    create_configured_table(game, configuration)
  end

  def create_configured_table(game, configuration)
    actor = Session.name.to_s
    allowed = GameRoomUI.login_scope(self, user: actor)
    game_id = game.id
    game_options = configuration.fetch(:game_options)
    if (preparation = game.build_table_preparation(self))
      game_options = preparation.prepare(game_options)
      return if game_options == nil
    end
    privacy = configuration.fetch(:private_table) || game.private_table_required?(game_options)

    result = run_network_task(_("Creating table")) do
      next unless allowed.call
      if (current = @lobby.current_table_for(actor))
        next [current, @transport.membership_token(current)]
      end
      next unless allowed.call

      created = @lobby.create_table(
        name: configuration.fetch(:table_name) { default_table_name },
        game: game_id,
        owner: actor,
        game_options: JSON.generate(game_options),
        private_table: privacy,
        history_capacity: game.session_history_capacity(game_options)
      )
      activate_table_transport(created&.table)
      created
    end
    return unless result && allowed.call
    return offer_existing_table(*result, allowed: allowed) if result.is_a?(Array)

    if result.created?
      self.class.announce_new_public_table(result.table) unless privacy
      play_game_sound("connect")
      created_message = _("You created a room.").to_s.sub(/\.\z/, "")
      speak("#{created_message}: #{game_name(game_id)}.")
      # The first focused field is Start game. Let the creation confirmation
      # finish before its focus announcement instead of cutting it off.
      speech_wait
    end
    show_table_screen(result.table)
  end

  def offer_existing_table(table, membership, allowed:)
    # This is a return to the same visit, never a new join. A table ID alone
    # does not identify a visit after leaving and rejoining.
    attached = -> { membership && @transport.membership_token(table).equal?(membership) }
    return alert(_("This table is no longer available.")) unless attached.call
    choice = GameRoomUI.choose_index(_("You are already at another table."),
      [_("Return to the table"), _("Cancel")], program: self, index: 1, valid: allowed)
    return unless choice == 0 && allowed.call
    return alert(_("This table is no longer available.")) unless attached.call

    show_table_screen(table)
  end

  def saved_games
    entry = @saved_game_store
    return entry.last if entry && entry.first.call
    owner = Session.name.to_s.dup
    valid = GameRoomUI.login_scope(self, user: owner)
    store = build_saved_games(owner, valid)
    @saved_game_store = [valid, store]
    store
  end

  def build_saved_games(owner, valid)
    AccountSavedGames.new(self, owner: owner, valid: valid)
  end

  def saved_game_task(valid, title, **options)
    return unless valid.call
    result = run_network_task(title, **options) { yield if valid.call }
    result if valid.call
  rescue AccountSavedGames::AccountChanged
    nil
  end

  def fetch_saved_game(store, id, valid)
    # A missing entry is a successful read. Cancellation and transport
    # errors already have their own presentation in the task boundary.
    result = saved_game_task(valid, _("Loading saved game")) { [store.fetch(id)] }
    return unless result && valid.call
    alert(_("The saved game is no longer available.")) unless result.first
    result.first
  end

  def save_current_game(table, session, game, &after_save)
    GameRoomTournamentMarker.ensure_savable!(table, session)
    valid = GameRoomUI.login_scope(self)
    table_id = @lobby.table_id(table)
    visit = GameRoomUseCases::SaveGame::OwnerVisit.new(@transport, table_id, table['owner'], valid)
    before = saved_game_task(visit.method(:current?), _("Checking game before saving"), ui: :none) { @games.snapshot_for(session) }
    return false if before == nil
    GameRoomUseCases::SaveGame.check_capacity!(@games.players_for(before.session), table["owner"])
    error = game.save_game_error(game.replay(before.session, before.events, @games))
    if error != nil
      alert(error) if visit.current?
      return false
    end
    return false unless visit.current? && confirm(_("Save this game and close the table for everyone?")) && visit.current?

    store = saved_games
    saved_replay = nil
    result = saved_game_task(valid, _("Saving game")) do
      next unless visit.current?
      tournament=(@ordinary_tournament_services || {}).values.filter_map{|service|service&.saved_match_reference(table,session)}.first
      next unless visit.current?
      GameRoomUseCases::SaveGame.new(repository: @games, transport: @transport, archives: -> { store })
        .call(table: table, table_id: table_id, session: session, game: game, visit: visit, tournament: tournament) do |replay|
          saved_replay = replay
        end
    end
    return false if !result

    forget_room_membership(table)
    play_game_sound("disconnect")
    alert(_("The game has been saved."))
    after_save.call(saved_replay) if after_save && saved_replay && valid.call
    true
  rescue GameRoomUseCases::SaveGame::NoRoomForOwner
    alert(_("This game cannot be saved. All %{maximum} places are taken, so there would be no place for you when you resume it.") % {
      maximum: LobbyRepository::MAX_ROOM_CAPACITY
    }) if valid.call
    false
  rescue AccountSavedGames::NoSpace
    alert(_("There is not enough space on your account to save this game.")) if valid.call
    false
  rescue AccountSavedGames::UploadUnconfirmed
    alert(_("The save could not be confirmed. Check Saved games before trying again.")) if valid.call
    false
  rescue GameRoomUseCases::SaveGame::CloseUnconfirmed
    alert(_("The game was saved, but we could not confirm that the table was closed.")) if valid.call
    false
  rescue GameRoomTournamentMarker::SavingDisabled
    alert(_("Tournament games cannot be saved or resumed from a saved game."))
    false
  rescue GameRoomTournaments::OrdinaryMatchService::Blocked => error
    alert(_("Tournament table operation blocked: %{reason}")%{reason:error.code})
    false
  rescue GameRoomTournaments::Publication::Invalid, GameRoomTournaments::OperationJournal::Error, GameRoomTournaments::ServerPlanArchive::Unconfirmed,
      GameRoomTournaments::ServerPlanArchive::ContextChanged
    alert(_("Tournament table or result not confirmed. Check Operations before trying again."))
    false
  rescue ArgumentError, IOError, SystemCallError => error
    Log.warning("ELTEN Game Room save failed: #{error.class}") if defined?(Log)
    alert(_("The game could not be saved. The table was not closed by this operation."))
    false
  end

  def save_table_history(entries,game: nil,players: [])
    # Own the source before background work. The recording library converts
    # the original encoding and line endings, once, outside the UI handler.
    library=recording_library
    texts=entries.to_a.map { |entry| (entry.respond_to?(:text) ? entry.text : entry).to_s.dup }
    roster=players.map { |player| player.to_s.dup }
    title=game ? GameRoomContent.utf8(game.name) : _("Table history")
    return false unless save_to_recording_library(library, _("Saving table history")) { library.save_text(texts,game_name:title,players:roster) }
    alert(_("The history has been added to Histories and replays."))
    true
  rescue ArgumentError, EncodingError, IOError, SystemCallError => error
    Log.warning("ELTEN Game Room table history save failed: #{error.class}: #{error.message}") if defined?(Log)
    alert(_("The table history could not be saved."))
    false
  end

  def show_resumable_games
    valid = GameRoomUI.login_scope(self)
    return unless valid.call
    store = saved_games
    while valid.call
      rows = saved_game_task(valid, _("Loading saved games")) { store.list }
      return if rows == nil
      if rows.empty?
        alert(_("You have no saved games."))
        return
      end
      selected = select_saved_game_item(rows.map { |row|
        _("%{game}; %{date}; %{players}") % { game: game_name(row["game"]),
          date: Time.at(row["saved_at"]).strftime("%Y-%m-%d %H:%M"),
          players: row["players"].map { |player| GameRoomParticipants.display_name(player) }.join(", ") }
      }, _("Saved games"), valid: valid)
      return if selected == nil || !valid.call
      row = rows[selected]
      operation = select_saved_game_item([_("Resume game"), _("Information"), _("Delete saved game")], game_name(row["game"]), valid: valid)
      return unless valid.call
      case operation
      when 0
        row = fetch_saved_game(store, row["id"], valid)
        return unless row
        table = create_saved_game_table(row)
        if table != nil && valid.call
          show_table_screen(table)
          return
        end
      when 1
        row = fetch_saved_game(store, row["id"], valid)
        return unless row
        game = game_definition(row["game"])
        store.validate(row, game: game)
        speak(game.table_options_announcement(game.options_from_json(row["options"]))) if game && valid.call
      when 2
        saved_game_task(valid, _("Deleting saved game")) { store.delete(row["id"]) } if confirm(_("Delete this saved game?"))
      end
    end
  rescue ArgumentError, IOError, SystemCallError
    alert(_("The saved game storage is damaged or incompatible.")) if valid.call
  end

  def select_saved_game_item(labels, header, valid: nil)
    GameRoomUI.choose_index(header, labels, program: self, valid: valid)
  end

  def create_saved_game_table(saved)
    transport_valid, login_valid = invitation_account_guard, GameRoomUI.login_scope(self)
    allowed = -> { transport_valid.call && login_valid.call }
    unless allowed.call
      @saved_game_table_preparation = nil
      return nil
    end
    GameRoomTournamentMarker.ensure_savable!(saved)
    game = game_definition(saved["game"])
    saved_games.validate(saved, game: game)
    actor = Session.name.to_s.dup
    required_seats = GameRoomUseCases::SaveGame.required_seats(saved["players"], actor)
    if required_seats > LobbyRepository::MAX_ROOM_CAPACITY
      alert(_("This saved game needs %{count} seats, but tables support at most %{maximum}.") % {
        count: required_seats, maximum: LobbyRepository::MAX_ROOM_CAPACITY
      })
      return nil
    end
    checked = run_network_task(_("Checking the current table"), ui: :none) do
      [@lobby.current_table_for(actor)] if allowed.call
    end
    return nil if checked == nil || !allowed.call
    current = checked.first
    intent = @saved_game_table_preparation
    if intent && (!current || !intent[:identity] || intent[:identity] != saved_game_preparation_identity(current) || current["resume_save_id"] != saved["id"])
      @saved_game_table_preparation = nil
    end
    if current != nil
      if current["resume_save_id"] == saved["id"]
        GameRoomTournamentMarker.ensure_savable!(current)
        return current unless @saved_game_table_preparation
      else
        alert(_("You are already at another table."))
        return nil
      end
    else
      prepared = create_saved_game_continuation(saved, game, actor, allowed: allowed)
      return nil if prepared == nil || !allowed.call
      row = prepared.table
      unless prepared.created?
        # Another entry may have acquired a table after the first check. Reuse
        # only this archive's continuation, without repeating its setup/invites.
        if row["resume_save_id"] == saved["id"]
          GameRoomTournamentMarker.ensure_savable!(row)
          return row
        end
        alert(_("You are already at another table."))
        return nil
      end
    end

    finish_saved_game_table_preparation(saved, actor, allowed: allowed)
  rescue GameRoomTournamentMarker::SavingDisabled
    alert(_("Tournament games cannot be saved or resumed from a saved game."))
    nil
  rescue GameRoomTournaments::OrdinaryMatchService::Blocked => error
    alert(_("Tournament table operation blocked: %{reason}")%{reason:error.code})
    nil
  rescue GameRoomTournaments::Publication::Invalid, GameRoomTournaments::OperationJournal::Error, GameRoomTournaments::ServerPlanArchive::Unconfirmed,
      GameRoomTournaments::ServerPlanArchive::ContextChanged
    alert(_("Tournament table or result not confirmed. Check Operations before trying again."))
    nil
  rescue ArgumentError => error
    Log.warning("ELTEN Game Room cannot restore saved game: #{error.message}") if defined?(Log)
    alert(_("This saved game is not compatible with this version or is damaged."))
    nil
  end

  def saved_game_preparation_identity(table, actor: Session.name)
    return nil unless table
    membership = @transport.membership_token(@lobby.table_id(table))
    return nil unless membership && !table["__live_session_id"].to_s.empty?
    [actor.to_s.downcase, table["resume_save_id"], @lobby.table_id(table), table["__live_session_id"], membership]
  end

  def create_saved_game_continuation(saved, game, actor, allowed:)
    run_network_task(_("Preparing saved game")) do
      next unless allowed.call
      current = @lobby.current_table_for(actor)
      next unless allowed.call
      next LobbyRepository::CreateResult.new(table: current, created: false) if current
      created = @lobby.create_table(name: saved["table_name"], game: saved["game"], owner: actor,
        game_options: saved["options"], private_table: saved["private"], resume_save_id: saved["id"],
        history_capacity: game.session_history_capacity(game.options_from_json(saved["options"])),
        bot_count: saved["players"].count { |player| GameRoomParticipants.bot?(player) },
        bot_names: saved["players"].select { |player| GameRoomParticipants.bot?(player) }.map { |player| GameRoomParticipants.bot_name_token(player) })
      if created.created?
        # Keep only our own unfinished preparation, before the first stage
        # that can fail. Another retained room is never implicitly repaired.
        recipients = saved["players"].reject do |player|
          GameRoomParticipants.bot?(player) || GameRoomParticipants.same?(player, actor)
        end
        recipients = [] unless game.table_invitations_allowed?(game.options_from_json(saved["options"]))
        @saved_game_table_preparation = {
          identity: saved_game_preparation_identity(created.table, actor: actor), activated: false, recipients: recipients,
          observer: !GameRoomParticipants.includes?(saved["players"], actor)
        }
      end
      created
    end
  end

  def finish_saved_game_table_preparation(saved, actor, allowed:)
    intent = @saved_game_table_preparation
    preparation_current = lambda do |table|
      allowed.call && intent && intent[:identity] && @saved_game_table_preparation.equal?(intent) &&
        intent[:identity] == saved_game_preparation_identity(table) && table["resume_save_id"] == saved["id"] &&
        GameRoomParticipants.same?(actor, Session.name) && GameRoomParticipants.same?(@lobby.owner_of(table), actor) &&
        @lobby.waiting?(table)
    end
    row = run_network_task(_("Preparing saved game")) do
      next unless allowed.call
      current = @lobby.current_table_for(actor)
      next unless allowed.call
      snapshot = @lobby.snapshot_for(current, force: true) if preparation_current.call(current)
      next unless allowed.call
      unless snapshot && preparation_current.call(snapshot.table)
        @saved_game_table_preparation = nil
        next :unavailable
      end
      unless intent[:activated]
        unless activate_table_transport(snapshot.table)
          @saved_game_table_preparation = nil
          next :unavailable
        end
        intent[:activated] = true
      end
      next unless allowed.call
      # A lost acknowledgement may still have applied this role. Read it
      # before retrying; ownership of the archive is not a playing seat.
      if intent[:observer] && !snapshot.observer?(actor)
        snapshot = @lobby.set_observer(snapshot.table, actor, true)
        next unless allowed.call
        unless snapshot && preparation_current.call(snapshot.table) && snapshot.observer?(actor)
          @saved_game_table_preparation = nil
          next :unavailable
        end
      end
      snapshot.table
    end
    return nil unless allowed.call
    if row == :unavailable
      alert(_("This table is no longer available."))
      return nil
    end
    return nil unless row

    return nil unless send_saved_game_invitations(row, actor, intent, preparation_current, allowed: allowed)
    return nil unless allowed.call
    @saved_game_table_preparation = nil
    speak(_("The table is waiting for the original players. Start the game when everyone has joined."))
    row
  end

  def send_saved_game_invitations(row, actor, intent, preparation_current, allowed:)
    intent[:recipients].dup.each do |player|
      sent = run_network_task(_("Sending invitation"), ui: :none) do
        unless preparation_current.call(@lobby.current_table_for(actor))
          @saved_game_table_preparation = nil
          next :unavailable
        end
        result = deliver_table_invitation(row, player, continuation: true)
        intent[:recipients].delete(player) if result
        [result]
      end
      return false unless allowed.call
      if sent == :unavailable
        alert(_("This table is no longer available."))
        return false
      end
      return false unless sent
      unless sent.first
        alert(_("The operation could not be completed. Please try again."))
        return false
      end
    end
    true
  end

  def resume_saved_game_at_table(row, state)
    GameRoomTournamentMarker.ensure_savable!(row)
    valid = GameRoomUI.login_scope(self)
    return unless valid.call
    store = saved_games
    saved = fetch_saved_game(store, row["resume_save_id"], valid)
    return unless saved && valid.call
    GameRoomTournamentMarker.ensure_savable!(saved)
    game = state.game
    restoration = store.restored_data(saved, game: game, table_id: @lobby.table_id(row))
    missing = restoration[:players].reject { |player| GameRoomParticipants.includes?(state.room.game_participants, player) }
    unless missing.empty?
      alert_missing_start_players(missing)
      return nil
    end
    started = saved_game_task(valid, _("Resuming game")) do
      @games.restore_session(table: row, game: game.id, players: restoration[:players], options: saved["options"], restore: restoration)
    end
    return nil if started == nil

    # The server has accepted the complete archive, including private-state
    # restoration. Consume only this save, not while merely preparing its room.
    removed = saved_game_task(valid, _("Deleting saved game"), silent: true) do
      store.delete(saved["id"])
      true # Already absent is also a successful cleanup.
    rescue IOError, SystemCallError => error
      Log.warning("Power Games resumed save cleanup failed: #{error.class}: #{error.message}") if defined?(Log)
      false
    end
    return unless valid.call
    unless removed
      alert(_("The game was resumed, but its saved copy could not be deleted. Remove it from Saved games."))
    end
    # A cleanup or table-status error must not report the confirmed restoration
    # as failed or start a second game. The original save is not a rollback point.
    saved_game_task(valid, _("Updating table"), ui: :none) { @lobby.set_game_active(row, true) }
    started if valid.call
  rescue GameRoomLiveSessionStore::StartRosterChanged => error
    alert_missing_start_players(error.missing) if valid.call
    nil
  rescue GameRoomLiveSessionStore::StartOwnerChanged
    alert(_("Only the table master may start a game.")) if valid.call
    nil
  rescue GameRepository::RestoreConflict
    alert(_("The game has already started.")) if valid.call
    nil
  rescue GameRoomLiveSessionStore::ArchiveTooLarge
    alert(_("This saved game is too large for this table. It is still in Saved games.")) if valid.call
    nil
  rescue GameRoomTournamentMarker::SavingDisabled
    alert(_("Tournament games cannot be saved or resumed from a saved game."))
    nil
  rescue GameRoomTournaments::OrdinaryMatchService::Blocked => error
    alert(_("Tournament table operation blocked: %{reason}")%{reason:error.code})
    nil
  rescue GameRoomTournaments::Publication::Invalid, GameRoomTournaments::OperationJournal::Error, GameRoomTournaments::ServerPlanArchive::Unconfirmed,
      GameRoomTournaments::ServerPlanArchive::ContextChanged
    alert(_("Tournament table or result not confirmed. Check Operations before trying again."))
    nil
  rescue ArgumentError, IOError, SystemCallError => error
    Log.warning("ELTEN Game Room restore failed: #{error.class}") if defined?(Log)
    alert(_("This saved game is not compatible with this version or is damaged."))
    nil
  end

  def show_join_table
    selected_index = 0
    loop do
      snapshots = run_network_task(_("Loading available tables")) do
        @lobby.open_table_snapshots(hide_inactive: true)
      end
      return if snapshots == nil
      if snapshots.empty?
        alert(_("There are no open tables."))
        return
      end

      game_ids = ordered_game_ids(snapshots)
      selected_index = [selected_index, game_ids.length - 1].min
      action = nil
      games = ListBox.new(
        game_ids.map { |game_id| game_lobby_label(game_id) },
        header: _("Join a table"),
        index: selected_index,
        quiet: true
      )
      open_button = Button.new(_("Open"))
      back_button = Button.new(_("Back"))
      form = GameRoomUI::Form.new([games, open_button, back_button], program: self, quiet: true)
      form.accept_button = open_button
      form.cancel_button = back_button
      form.hide(open_button)
      form.hide(back_button)
      open_button.on(:press) do
        selected_index = games.index.to_i
        action = :open
        form.resume
      end
      back_button.on(:press) do
        action = :back
        form.resume
      end

      form.wait
      return if action != :open
      entered = show_tables_for_game(game_ids[selected_index])
      return if entered == true
    end
  end

  def show_tables_for_game(game_id)
    selected_index = 0
    loop do
      snapshots = run_network_task(_("Loading tables")) do
        @lobby.open_table_snapshots(game: game_id, hide_inactive: true)
      end
      return false if snapshots == nil
      if snapshots.empty?
        alert(_("There are no open tables for this game."))
        return false
      end

      selected_index = [selected_index, snapshots.length - 1].min
      action = nil
      tables = ListBox.new(
        snapshots.map { |snapshot| table_join_label(snapshot) },
        header: game_name(game_id),
        index: selected_index,
        quiet: true
      )
      join_button = Button.new(_("Join"))
      back_button = Button.new(_("Back"))
      form = GameRoomUI::Form.new([tables, join_button, back_button], program: self, quiet: true)
      form.accept_button = join_button
      form.cancel_button = back_button
      form.hide(join_button)
      form.hide(back_button)
      roster_reader = GameRoomTableRosterReader.new(loader: ->(snapshot) { @lobby.discovered_roster(snapshot) },
        selected: -> { snapshots[tables.index.to_i] }, id_for: method(:table_preview_key),
        active: -> { form.fields[form.index.to_i].equal?(tables) }, speaker: ->(text) { speak(text) })
      options_reader = GameRoomTableOptionsReader.new(loader: ->(snapshot) { @lobby.discovered_options(snapshot) },
        selected: -> { snapshots[tables.index.to_i] }, id_for: method(:table_preview_key),
        active: -> { form.fields[form.index.to_i].equal?(tables) }, speaker: ->(text) { speak(text) },
        game_for: ->(id) { game_definition(id) })
      bind_table_preview_readers(form, tables, roster_reader, options_reader)
      join_button.on(:press) do
        # The settings reader below uses the same selected snapshot as Join.
        selected_index = tables.index.to_i
        action = :join
        form.resume
      end
      back_button.on(:press) do
        action = :back
        form.resume
      end

      begin
        form.wait
      ensure
        roster_reader.close
        options_reader.close
      end
      return false if action != :join

      result = join_table_snapshot(snapshots[selected_index])
      return false if result == nil
      if result == :transport_failed
        alert(_("The real-time connection to this table could not be established. Please try again."))
        next
      end

      case result.status
      when :joined, :already_here
        announce_joined_room(result.table) if result.status == :joined
        show_table_screen(result.table)
        return true
      when :already_at_another_table
        alert(_("You are already at another table."))
        show_table_screen(result.table)
        return true
      when :full
        alert(_("This table is full."))
      when :closed
        self.class.cancel_new_table_notice(snapshots[selected_index]&.table)
        alert(_("This table is no longer available."))
      end
    end
  end

  def bind_table_preview_readers(form, tables, roster_reader, options_reader)
    [options_reader, roster_reader].each do |reader|
      tables.on(:move) { reader.invalidate }
      tables.on(:blur) { reader.invalidate }
      form.add_timer(FormTimer.new(0.1, repeat: true) { reader.update })
    end
    form.bind_context do |menu|
      menu.option(_("Read the table participants"), nil, "w") { roster_reader.request }
      menu.option(_("Read the table variant and settings"), nil, "r") { options_reader.request }
    end
    GameRoomContextHelp.replace([tables], [
      GameRoomContextHelp.shortcut_tip("Ctrl+R", _("Read the table variant and settings")),
      GameRoomContextHelp.shortcut_tip("Ctrl+W", _("Read the table participants"))])
  end

  def join_table_snapshot(snapshot)
    return nil if snapshot == nil
    allowed = invitation_account_guard
    user = Session.name.to_s.dup
    return nil unless allowed.call
    return nil unless game_join_allowed?(snapshot.table)

    result = run_network_task(_("Joining table")) do
      next :transport_failed unless allowed.call
      selected_table = snapshot.table
      pending_invitations = optional_invitations_for_table(selected_table)
      next :transport_failed unless allowed.call
      guest_visit = nil
      if @transport.live_store?
        status = establish_invited_table_transport(selected_table) { |token| guest_visit = token }
        unless [:joined, :already_here].include?(status)
          next LobbyRepository::JoinResult.new(table: selected_table, status: status, members: [])
        end
      else
        connected = establish_table_transport(selected_table, bootstrap: true)
        next :transport_failed if !connected
      end
      next :transport_failed unless allowed.call

      joined = @lobby.join_table(selected_table, user, announce: false)
      next :transport_failed unless allowed.call
      apply_game_join_role(joined.table) if joined.entered?
      next :transport_failed unless allowed.call
      if joined&.entered?
        complete_joined_table_invitations(joined.table, pending_invitations)
      elsif guest_visit
        @transport.deactivate_table(table_id: selected_table, deferred: true, expected_guest: guest_visit)
      end
      allowed.call ? joined : :transport_failed
    end
    allowed.call ? result : nil
  rescue TableJoinRejected => error
    alert(error.message) if allowed.call
    nil
  end

  def pending_invitations_for_table(row)
    return [] if row == nil

    @invitations.pending_for(Session.name, tables: [row]).select do |invitation|
      invitation.table_id == @lobby.table_id(row)
    end
  end

  # Opening a public room manually is not an invitation acceptance. Missing
  # receipts may not block it, but a failed check must block an explicit switch.
  def optional_invitations_for_table(row)
    pending_invitations_for_table(row)
  rescue StandardError => error
    Log.warning("ELTEN Game Room joined-table invitation lookup failed: #{error.class}: #{error.message}") if defined?(Log)
    []
  end

  def complete_joined_table_invitations(row, invitations)
    allowed = invitation_account_guard
    user = Session.name.to_s.dup
    return false unless allowed.call
    return false unless invitations.to_a.all? { |invitation| invitation.recipient.casecmp?(user) }
    self.class.table_watch_receiver.resolve(row["__live_session_id"])
    invitations.to_a.each do |invitation|
      return false unless allowed.call
      begin
        @invitations.respond(invitation, recipient: user, response: "accepted")
      rescue StandardError => error
        Log.warning("ELTEN Game Room joined-table invitation response failed: #{error.class}: #{error.message}") if defined?(Log)
      end
    end
    return false unless allowed.call
    revoke_table_invitation_notifications(@lobby.table_id(row), live_session_id: row["__live_session_id"])
  end

  def select_game(header, game_ids, descriptions: false)
    labels = game_ids.map { |game_id| descriptions ? game_lobby_label(game_id) : game_name(game_id) }
    selected = GameRoomUI.choose_index(header, labels, program: self)
    selected.nil? ? nil : game_ids[selected]
  end

  def configure_game_options(game, **options)
    GameRoomOptionEditor.new(program: self,
      defaults: method(:remembered_game_option_defaults),
      remember: method(:remember_multiple_choice_options), alert: ->(message) { alert(message) }).edit(game, **options)
  end

  def remembered_game_option_defaults(game, definitions)
    defaults = {}
    preferences = read_json("game_option_preferences.json", default: {})
    stored = preferences.is_a?(Hash) ? preferences[game.id.to_s] : nil
    return game.table_creation_options if !stored.is_a?(Hash)

    game.remembered_option_definitions(definitions).each do |definition|
      key = definition.key.to_s
      defaults[key] = stored[key] if stored.key?(key)
    end
    game.remembered_table_creation_options(defaults)
  rescue StandardError => error
    Log.warning("ELTEN Game Room could not read option preferences: #{error.class}: #{error.message}") if defined?(Log)
    game.table_creation_options
  end

  def remember_multiple_choice_options(game, definitions, options)
    remembered = game.remembered_option_definitions(definitions, options: options)
    return if remembered.empty?

    update_json("game_option_preferences.json", default: {}) do |root|
      root = {} if !root.is_a?(Hash)
      stored = root[game.id.to_s]
      stored = {} if !stored.is_a?(Hash)
      remembered.each do |definition|
        key = definition.key.to_s
        stored[key] = options[key]
      end
      root[game.id.to_s] = stored
      root
    end
  rescue StandardError => error
    Log.warning("ELTEN Game Room could not save option preferences: #{error.class}: #{error.message}") if defined?(Log)
  end

  def table_game_view_spec(state)
    if !state.waiting? && state.replay != nil && state.game != nil
      state.game.game_view_spec(state.replay, Session.name)
    else
      state.game ? state.game.waiting_view_spec(Session.name, history_empty_label: _("No games have been played yet")) :
        GameRoomLayout::ViewSpec.new(history_empty_label: _("No games have been played yet"))
    end
  end

  def show_table_screen(row)
    previous_reports = @question_reports
    return if row == nil
    if row['tournament_match']
      return unless server_feature_available?(:tournaments)
      linked=run_network_task(_("Checking tournament match"),ui: :none){attach_tournament_table_on_worker(row,presentation_only:true)}
      return unless linked
    end
    announce_table_server_availability(row)

    @question_reports = if game_definition(row["game"])&.respond_to?(:reportable_question)
      GameRoomQuizReports::Tracker.new(user: Session.name, current_user: -> { Session.name })
    end
    closed_normally = false
    result = catch(:game_room_table_switch) do
      value = run_table_screen(row)
      closed_normally = true
      value
    end
    # Only after the entire table screen has closed and its monitors stopped.
    # Accepting an invitation also leaves the table. Preserve its destination;
    # cancelling Leave or an unrelated exception does not open a report.
    GameRoomQuizReports::Review.new(self, @question_reports).run if @question_reports && !@question_reports.empty?
    throw(:game_room_table_switch, result) unless closed_normally
    result
  ensure
    @question_reports = previous_reports
  end

  def run_table_screen(row)
    previous_network_view = @table_network_view
    return if row == nil

    @table_layouts ||= {}
    table_id = @lobby.table_id(row)
    layout = nil
    background_table = prepared_screen = nil
    last_room_state = nil
    quiet_reentry = false
    chat_sends = GameRoomUI::ChatSendBuffer.new
    chat_context = lambda do
      {table_id: table_id, session_id: layout&.session_id, actor: Session.name,
        membership: (@transport.membership_token(table_id) if @transport.respond_to?(:membership_token))}
    end
    synchronizer = GameRoomSync::Controller.new(
      transport: @transport, table_id: table_id,
      reconnect: -> { activate_table_transport(row) }
    )
    loop do
      # Keep the monitor alive through room commands/dialogs too. A native
      # window can cover Start/inviting/settings after the waiting form resumes.
      if background_table
        layout.activity_cursor = background_table.activity_cursor
        prepared_screen = background_table.take_game_screen
        stop_table_background(background_table)
        background_table = nil
      end
      state = table_screen_state(row, layout, synchronizer, last_room_state)
      next if state == :retry
      return if state == nil
      last_room_state = state
      row = state.room.table
      layout = present_table_screen(state, layout, table_id, prepared_screen, synchronizer, chat_sends) { |created| layout = created }
      if state.active? || state.finished?
        chat_sends.clear
        layout.computer_changes.clear
        current_screen, prepared_screen = prepared_screen, nil
        return if run_active_table_screen(state, row, current_screen) == :exit
        quiet_reentry = true
        next
      end

      prepared_screen&.close_covered_session
      prepared_screen = nil
      history_navigator ||= GameRoomHistory::Navigator.new
      selection = bind_waiting_table_screen(state, row, layout, synchronizer, history_navigator, chat_sends, chat_context)
      background_table = start_waiting_table_background(state, row, layout)
      if chat_sends.pending?(**chat_context.call) && !synchronizer.recovery_pending?
        selection[:action] = :chat
      elsif !synchronizer.recovery_pending? && (command = layout.computer_changes.take(**waiting_computer_context(row, chat_context)))
        selection[:action], selection[:participant] = command
      else
        quiet_reentry ? layout.wait_without_announcement : layout.form.wait
      end
      outcome = execute_waiting_table_action(selection, state, row, layout, chat_sends, chat_context, synchronizer)
      return if outcome == :exit
      quiet_reentry = outcome == :quiet
    end
  ensure
    chat_sends&.clear
    layout&.computer_changes&.clear
    @table_network_view = previous_network_view
    stop_table_background(background_table) if background_table
    prepared_screen&.close_covered_session
    layout&.begin_bindings
    @table_layouts&.delete(table_id) if table_id != nil
  end

  def table_screen_state(row, layout, synchronizer, last_room_state)
    state = load_room_state(row, title: _("Updating table"), synchronizer: synchronizer,
      ui: layout&.focus_location.to_a[0] == :chat ? layout.chat : :none)
    return state unless state == :unavailable
    return last_room_state unless last_room_state == nil

    event = GameScreen.wait_for_connection(synchronizer, program: self,
      leave_table: -> { leave_table_from_screen(row) })
    event && [:closed, :left_table].include?(event.kind) ? nil : :retry
  end

  def present_table_screen(state, layout, table_id, prepared_screen, synchronizer, chat_sends)
    snapshot = state.room
    row = snapshot.table
    own_table = GameRoomParticipants.same?(@lobby.owner_of(row), Session.name)
    if prepared_screen
      prepared_screen.send(:present_session_membership, snapshot.members)
    else
      play_game_sounds(room_membership_tracker(row).observe(snapshot.members))
    end
    activity_cursor = announce_new_table_activity(state.activity_entries, after_id: layout&.activity_cursor)
    synchronizer.update_session(state.session_id(@games))
    options = {
      view_spec: table_game_view_spec(state), history_items: room_history_items(state, state.activity_entries),
      user_items: room_user_rows(state), users_header: table_header(snapshot),
      phase: state.phase, own_table: own_table
    }
    if layout == nil
      layout = GameRoomLayout::Screen.new(**options)
      # The caller owns cleanup even if a later presentation step raises.
      yield layout
      layout.form.game_room_program = self
      @table_layouts[table_id] = layout
    else
      layout.update(**options)
    end
    layout.session_id = state.session_id(@games)
    @table_network_view = {layout: layout, table_id: table_id, synchronizer: synchronizer, chat_sends: chat_sends}
    layout.activity_cursor = activity_cursor
    layout.primary_button.label = table_start_label(state)
    layout.voice_button.voice_membership = table_voice_membership
    layout.voice_button.voice_table = row
    layout
  end

  def run_active_table_screen(state, row, prepared_screen)
    result = run_game_screen(state.session, state.game, table: row, prepared_screen: prepared_screen)
    if result == :room_closed
      forget_room_membership(row)
      return :exit
    end
    return :exit if result == :saved || result == :left_table
    start_new_game(row) if result == :restart
    return :exit if result == :back && leave_table_from_screen(row)
    :continue
  end

  def show_table_voice(table)
    require_relative 'lib/table_voice_screen'
    button=@table_layouts.to_h[table['__id']]&.voice_button
    button.voice_membership=table_voice_membership if button
    GameRoomTableVoiceScreen.new(program:self,transport:@transport,table:table_voice_context(table)).run
  end
  public :show_table_voice

  def self.table_voice_membership
    return unless defined?(Conference)
    require_relative 'lib/table_voice_membership'
    user=Session.name.to_s.downcase
    if !@table_voice_membership || @table_voice_user!=user
      @table_voice_user=user
      @table_voice_membership=GameRoomTableVoiceMembership.new(conference:Conference)
    end
    @table_voice_membership
  end
  def self.tick_table_voice(program)
    membership=@table_voice_membership
    return unless membership
    @statistics_extension&.trigger('table_voice_leave') if membership.departure_due?
    program.send(:alert,_("Could not disconnect the voice conversation. Open Conferences to leave it.")) if membership.take_departure_warning
  end
  def table_voice_membership
    self.class.table_voice_membership
  end
  public :table_voice_membership

  def remember_table_voice(table)
    table_voice_membership&.remember(table)
  end

  def toggle_conference_microphone
    GameRoomConferenceControls.toggle_microphone
  end

  def waiting_computer_context(row, chat_context)
    chat_context.call.merge(owner: @lobby.owner_of(row),
      ownership: (@transport.ownership_token(row) if @transport.respond_to?(:ownership_token)))
  end

  def bind_waiting_table_screen(state, row, layout, synchronizer, history_navigator, chat_sends, chat_context)
    layout.begin_bindings
    layout.back_button.label = _("Leave")
    form = layout.form
    GameRoomHistory.bind(form) do |operation, value|
      entries = room_history_entries(state, state.activity_entries)
      message = history_navigator.navigate(entries, operation, value, view: layout.history,
        focused: form.fields[form.index.to_i].equal?(layout.history))
      speak(message.to_s) unless message.to_s.empty?
    end
    selection = {action: nil, participant: nil}
    pending_computer = ->(action, participant) {
      layout.computer_changes.enqueue(action, participant, **waiting_computer_context(row, chat_context))
    }
    dispatch = lambda do |requested, selected = nil|
      if form.game_room_pending_operation
        if requested == :rules && state.game
          book = state.game.rule_book(options: state.game.options_from_json(row["game_options"]))
          GameRoomScreens::GameRules.new(book, program: self, audio_tutorial: state.game.audio_tutorial_entries).open_on(form)
        elsif !pending_computer.call(requested, selected)
          form.game_room_pending_operation.reject_action
        end
        next
      end
      next if selection[:action] != nil

      selection[:action] = requested
      selection[:participant] = selected
      form.resume
    end
    layout.primary_button.on(:press) { dispatch.call(:start_game) }
    layout.bind_status_commands { |command| dispatch.call(:local_game_command, command) }
    layout.back_button.on(:press) { dispatch.call(:leave) }
    layout.voice_button.on(:press) { dispatch.call(:voice) }
    bind_waiting_table_chat(layout, row, selection, chat_sends, chat_context, dispatch)
    bind_waiting_table_participants(layout, state, row, selection, dispatch, pending_computer: pending_computer)
    form.add_timer(FormTimer.new(GameScreen::TIMER_INTERVAL, repeat: true) do
      next if form.game_room_pending_operation
      next if selection[:action] != nil

      event = synchronizer.next_event
      next if event == nil

      selection[:action] = event.kind == :closed ? :closed : :refresh
      form.resume_for_refresh
    end)
    selection
  end

  def bind_waiting_table_chat(layout, row, selection, chat_sends, chat_context, dispatch)
    layout.chat.on_submit do
      pending = layout.form.game_room_pending_operation
      next if selection[:action] != nil && pending == nil
      if layout.chat.text.to_s.strip.empty?
        alert(_("Type a chat message first."))
      else
        result = chat_sends.enqueue(layout.chat, message: layout.chat.text,
          session_id: layout.session_id, table: row, actor: Session.name,
          membership: chat_context.call[:membership])
        pending&.reject_action if result == :full
        dispatch.call(:chat) if result == :queued && pending == nil
      end
    end
  end

  def bind_waiting_table_participants(layout, state, row, selection, dispatch, pending_computer: nil)
    GameRoomParticipantMenu.bind(layout, available: -> { waiting_table_actions(state, row) },
      game: state.game, options: state.game&.options_from_json(row["game_options"]), room: -> { state.room },
      control: -> { {active: state.active?, players: state.players, session: state.session, replay: state.replay} },
      control_denied: ->(message) { alert(message) },
      user_menu: ->(user) { usermenu(user) if selection[:action] == nil },
      pending_action: pending_computer,
      read_options: -> { announce_table_options(state.game, row) },
      settings: GameRoomParticipantMenu.settings_callback(state.game, program: self), &dispatch)
  end

  def waiting_table_actions(state, row)
    snapshot = state.room
    owner = @lobby.owner_of(row)
    [:invite_online, :invite_contacts, :rules, :save_table_history, :leave] +
      GameRoomParticipantMenu.role_actions(room: snapshot, viewer: Session.name, owner: owner) +
      (editable_table_state?(state) && state.game.team_assignment(state.game.options_from_json(row["game_options"]), players: snapshot.game_participants) ? [:edit_teams] : []) +
      GameRoomParticipantMenu.lifecycle_actions(active: state.active?, viewer: Session.name, owner: owner,
        compatible: !legacy_table?(row),
        restoring: state.session == nil && !row["resume_save_id"].to_s.empty?,
        frozen: state.session.to_h["__frozen"] && !state.session.to_h["__aborted"]) +
      GameRoomParticipantMenu.management_actions(
        room: snapshot, game: state.game, active: state.active?, viewer: Session.name, owner: owner,
        restoring: state.session == nil && !row["resume_save_id"].to_s.empty?
      )
  end

  def start_waiting_table_background(state, row, layout)
    return nil unless @transport.respond_to?(:live_store?) && @transport.live_store?
    GameRoomTableBackground.new(program: self, transport: @transport,
      repository: @games, lobby: @lobby, activity_repository: @table_activity,
      table: row, session_id: state.session_id(@games), activity_cursor: layout.activity_cursor, form: layout.form,
      screen_builder: ->(session, game, table) { build_game_screen(session, game, table: table, layout: nil) }).start
  end

  def execute_waiting_table_action(selection, state, row, layout, chat_sends, chat_context, synchronizer)
    action, participant = selection.values_at(:action, :participant)
    case action
    when :voice
      show_table_voice(layout.voice_button.voice_table || row)
    when :closed
      forget_room_membership(row)
      return :exit
    when :start_game
      start_new_game(row)
    when :local_game_command
      state.game&.run_room_command(self, participant, viewer: Session.name, **game_local_services)
    when :edit_options
      change_table_game_options(row)
    when :edit_teams
      change_table_teams(row)
    when :add_bot, :remove_bot, :bot_difficulty
      change_room_computer(row, action, participant)
    when :observe_next_game, :play_next_game
      change_observer_mode(row, action)
    when :make_observer, :make_player
      change_observer_mode(row, action, participant)
    when :transfer_master, :replace_player, :restore_player, :close_table
      return :exit if change_table_control(row, action, participant) == :closed
    when :rules
      show_game_rules(state.game, options: state.game&.options_from_json(row["game_options"]))
      return :normal
    when :save_table_history
      save_table_history(room_history_entries(state, state.activity_entries),game:state.game,
        players:state.players.map { |person| GameRoomParticipants.display_name(person) })
    when :invite_online
      show_invite_users(row, source: :online)
      return :normal
    when :invite_contacts
      show_invite_users(row, source: :contacts)
      return :normal
    when :chat
      send_waiting_table_chat(layout, chat_sends, chat_context, synchronizer)
    when :leave
      return leave_table_from_screen(row) ? :exit : :normal
    when :refresh
      # No command to execute; re-enter without another focus announcement.
    else
      return :normal
    end
    :quiet
  end

  def send_waiting_table_chat(layout, chat_sends, chat_context, synchronizer)
    intent = chat_sends.take(**chat_context.call) unless synchronizer.recovery_pending?
    return unless intent
    entry = nil
    begin
      entry = run_network_task(_("Sending chat message"), ui: :none) do
        synchronizer.synchronize(complete: false) do
          next unless intent.current?(**chat_context.call)
          @table_activity.append(table: intent.table, kind: "chat", message: intent.message, **intent.write_options)
        end
      end
      if entry != nil
        play_game_sound("chatmsg")
        text = @table_activity.text_for(entry, game_name: ->(id) { game_name(id) }, global: false)
        speak(text, stop: false, break_sequence: false) if !text.to_s.empty?
        intent.receipt.clear_if_current(layout.chat, session_id: layout.session_id)
      end
    ensure
      chat_sends.complete(intent, success: entry != nil)
    end
  end

  def stop_table_background(background)
    background.close
    if background.alive?
      EltenAPI::Tasks.run(title: _("Updating table"), ui: :none, cancellable: false, show_after: 5.0) { background.join }
    end
  end

  def leave_table_from_screen(row)
    own_table = GameRoomParticipants.same?(@lobby.owner_of(row), Session.name)
    question = _("Do you want to leave the table?")
    game = game_definition(row["game"])
    if own_table
      state = load_room_state(row, title: _("Updating table"))
      return false if state == nil || state == :unavailable
      if state.active? && state.room.members.any? { |user| !GameRoomParticipants.same?(user, Session.name) }
        error = game&.controller_change_error(state.replay)
        if error
          alert(error)
          return false
        end
      end
    end
    if game && game.private_table_required?(game.options_from_json(row["game_options"]))
      state ||= load_room_state(row, title: _("Updating table"))
      replay = state.respond_to?(:replay) ? state.replay : nil
      question = game.leave_confirmation(replay, Session.name, own_table: own_table) || question
    end
    choice = table_departure_choice(row, question)
    return false if choice == nil

    if block_given? && own_table && state&.active?
      successor=run_network_task(_("Updating table"),ui: :none) { @lobby.successor_for(state.room,Session.name) }
      if successor
        changed=change_table_control(row,:transfer_master,successor)
        return false unless changed && GameRoomParticipants.same?(@lobby.owner_of(changed.table),successor)
        return false unless yield(successor,state.replay)
      end
    end
    result = run_network_task(_("Leaving table")) do
      leave_current_table(row)
    end
    return false unless result

    self.class.cancel_new_table_notice(row)
    play_game_sound("disconnect")
    if choice == :table_only
      forget_room_membership(row, disconnect_voice: false)
    else
      forget_room_membership(row)
    end
    true
  end

  def table_departure_choice(row, question)
    local = table_voice_context(row)
    unless table_voice_membership&.connected_or_joining?(local)
      return confirm(question) ? :leave : nil
    end

    labels = [_('No'), _('Yes'), _('Leave only the table')].map { |label| GameRoomContent.utf8(label) }
    list = ListBox.new(labels, header: GameRoomContent.utf8(question), index: 0,
      flags: ListBox::Flags::AnyDir, quiet: true)
    accept = Button.new(GameRoomContent.utf8(_('Confirm')))
    cancel = Button.new(GameRoomContent.utf8(_('Cancel')))
    form = GameRoomUI::Form.new([list, accept, cancel], program: self, quiet: true)
    form.accept_button, form.cancel_button = accept, cancel
    form.hide(accept)
    form.hide(cancel)
    choice = nil
    accept.on(:press) { choice = [nil, :leave, :table_only][list.index]; form.resume }
    cancel.on(:press) { form.resume }
    form.wait
    choice
  end

  # Both an ordinary departure and accepting an invitation must obey the
  # private-phase guard. Rebuild it at the mutation boundary after any dialog.
  def table_departure_guard(row)
    room = @lobby.snapshot_for(row, force: true)
    return nil unless room && GameRoomParticipants.same?(@lobby.owner_of(room.table), Session.name) &&
      room.members.any? { |user| !GameRoomParticipants.same?(user, Session.name) }

    game = game_definition(room.table["game"])
    return nil unless game
    @games.control_change_guard(table: room.table, game: game,
      session: @games.session_for_table(room.table, force: true))
  end

  def leave_current_table(row)
    result = GameRoomSessionRunner.synchronize_table(program: self, table_id: @lobby.table_id(row), viewer: Session.name) do
      guard = table_departure_guard(row)
      left = @lobby.leave_table(row, Session.name, **(guard ? {control_guard: guard} : {}))
      left
    end
    revoke_closed_table_notifications(row) if result == :closed
    result
  end

  # Worker only, after confirmed closure. Cleanup failure must not undo a
  # departure or reinterpret host transfer as closing the shared table.
  def revoke_closed_table_notifications(row)
    GameRoomNotifications.revoke_closed_table(self, row)
  rescue StandardError => error
    Log.warning("Game Room closed-table notification cleanup failed: #{error.class}") if defined?(Log)
  end

  def change_room_computer(row, action, participant)
    return if GameRoomTournamentMarker.present?(row)
    state = load_room_state(row, title: _("Checking the table members"))
    return if state == nil || GameRoomTournamentMarker.present?(state.room.table, state.session)

    available = GameRoomParticipantMenu.management_actions(
      room: state.room, game: state.game, active: state.active?,
      viewer: Session.name, owner: @lobby.owner_of(state.room.table),
      restoring: state.session == nil && !state.room.table["resume_save_id"].to_s.empty?
    )
    return if !available.include?(action)
    return if action == :remove_bot && !GameRoomParticipants.includes?(state.room.bots, participant)

    if state.game.respond_to?(:bot_difficulty_choices) && [:add_bot,:bot_difficulty].include?(action)
      require_relative 'lib/power_empires/bot_setup'
      return GameRoomPowerEmpires::BotSetup.change(self,row,state,action,participant)
    end

    level = choose_computer_level(state.game) if action == :add_bot
    return nil if level == :cancelled
    previous_bots = state.room.bots.dup
    result = run_network_task(action == :add_bot ? _("Adding computer") : _("Removing computer")) do
      if action == :add_bot
        add_room_computer(row, state, level)
      else
        @lobby.remove_bot(row, snapshot: state.room, participant: participant)
      end
    end
    status = result.respond_to?(:status) ? result.status : result
    if action == :remove_bot && status == :updated
      @table_network_view&.dig(:layout)&.computer_changes&.removed(participant,
        before: previous_bots, after: result.snapshot.bots)
    end
    alert(_("This table is full.")) if status == :full
    alert(_("This table is no longer available.")) if status == :closed
    alert(_("Create a new table to add named computers.")) if status == :old_room
    if status == :updated && level
      alert(state.game.computer_added_announcement(result.snapshot.bots.last, level))
    end
    result
  end

  def add_room_computer(row, state, level)
    return @lobby.add_bot(row, snapshot: state.room) unless level
    room = @lobby.snapshot_for(row, force: true)
    return :closed unless room
    return :stale unless GameRoomParticipants.same?(@lobby.owner_of(room.table), Session.name)
    return :stale if @lobby.playing?(room.table) || !room.table['resume_save_id'].to_s.empty?
    @lobby.add_bot(room.table, snapshot: room) do |current, participant, bots|
      options = state.game.options_from_json(current['game_options'])
      JSON.generate(state.game.options_with_computer(options, bots: bots, participant: participant, level: level))
    end
  end

  def choose_computer_level(game)
    choices = game.computer_level_choices
    return nil if choices.empty?
    selected = :cancelled
    list = ListBox.new(choices.map(&:label), header: GameRoomContent.utf8(_("Computer level")),
      index: choices.index { |choice| choice.value == game.default_computer_level } || 0, quiet: true)
    accept, cancel = Button.new(_("Accept")), Button.new(_("Cancel"))
    form = GameRoomUI::Form.new([list, accept, cancel], program: self, quiet: true)
    form.accept_button, form.cancel_button = accept, cancel
    form.hide(accept)
    form.hide(cancel)
    accept.on(:press) { selected = choices.fetch(list.index).value; form.resume }
    cancel.on(:press) { form.resume }
    form.wait
    selected
  end

  def change_observer_mode(row, action, participant = nil)
    return change_table_control(row, action, participant) if [:transfer_master, :replace_player, :restore_player, :close_table].include?(action)
    return if GameRoomTournamentMarker.present?(row)
    game = game_definition(row["game"])
    return nil if game && !game.role_selection_allowed?(game.options_from_json(row["game_options"]))
    observing = [:observe_next_game, :make_observer].include?(action)
    participant ||= Session.name
    title = observing ? _("Enabling observer mode") : _("Enabling player mode")
    snapshot = run_network_task(title, ui: :none) do
      @lobby.set_observer(row, participant, observing)
    end
    return nil if snapshot == nil

    message = observing ? _("You will observe the next game.") : _("You will play in the next game.")
    speak(message, stop: false, break_sequence: false) if GameRoomParticipants.same?(participant, Session.name)
    snapshot
  rescue GameRoomNetworkErrors::RoleChangeUnavailable => error
    alert(error.reason == :not_owner ? _("Only the table master may change another user's role.") :
      _("This person is no longer at the table. Their role was not changed."))
    nil
  end

  def change_table_control(row, action, participant = nil, replacement: :choose)
    state = load_room_state(row, title: _("Updating table"))
    return unless state && GameRoomParticipants.same?(@lobby.owner_of(state.room.table), Session.name)
    if action == :close_table
      return unless confirm(_("Close the table for everyone?"))
      closed = run_network_task(_("Closing table")) do
        result = @lobby.close_table(state.room.table)
        revoke_closed_table_notifications(state.room.table) if result
        result
      end
      forget_room_membership(row) if closed
      return closed ? :closed : nil
    end
    error = GameRoomParticipantMenu.control_action_error(action, game: state.game, session: state.session,
      replay: state.replay, participant: participant, replacement: replacement)
    if error
      alert(error)
      return nil
    end
    players = state.session ? @games.players_for(state.session) : []
    if participant == nil
      return nil unless action == :transfer_master
      candidates = state.room.members.reject { |person| GameRoomParticipants.same?(person, Session.name) }
      participant = choose_table_participant(candidates, _("Choose the new table master"))
      return nil unless participant
    end
    if action != :transfer_master && (!state.active? || !GameRoomParticipants.includes?(players, participant))
      alert(_("Choose a player in the current game."))
      return nil
    end
    if action == :transfer_master && !GameRoomParticipants.includes?(state.room.members, participant)
      alert(_("This player is no longer at the table."))
      return nil
    end
    if action != :transfer_master
      candidates = GameRoomParticipantMenu.replacement_candidates(room: state.room, players: players,
        participant: participant, game: state.game, replay: state.replay)
      if replacement == :choose
        if candidates.empty?
          alert(_("There is nobody available to replace this player."))
          return nil
        end
        replacement = choose_table_participant(candidates, _("Choose the replacement"))
        return nil unless replacement
      end
      unless candidates.include?(replacement) || (replacement == nil && candidates.include?(:new_bot))
        alert(_("This participant cannot replace the selected player."))
        return nil
      end
      replacement = nil if replacement == :new_bot
    end
    run_network_task(_("Updating table"), ui: :none) do
      GameRoomSessionRunner.synchronize_table(program: self, table_id: @lobby.table_id(state.room.table), viewer: Session.name) do
        guard = @games.control_change_guard(table: state.room.table, game: state.game, session: state.session,
          player: action == :transfer_master ? nil : participant, replacement: replacement,
          transfer_to: action == :transfer_master ? participant : nil)
        if action == :transfer_master
          @transport.transfer_room_owner(state.room.table, participant, control_guard: guard)
        else
          @transport.replace_game_player(state.room.table, session_id: @games.session_id(state.session),
            player: participant, replacement: replacement, control_guard: guard)
        end
        @lobby.snapshot_for(state.room.table)
      end
    end
  end

  def choose_table_participant(candidates, header)
    labels = candidates.map do |person|
      person == :new_bot ? _("Add a new computer in this place") : GameRoomParticipants.display_name(person)
    end.map { |label| GameRoomContent.utf8(label) }
    selected = GameRoomUI.choose_index(header, labels, program: self)
    selected.nil? ? nil : candidates[selected]
  end

  def show_invite_users(row, source:)
    return if !invitation_sending_available?
    current_account = invitation_account_guard
    return unless current_account.call
    game = game_definition(row["game"])
    return if game && !game.table_invitations_allowed?(game.options_from_json(row["game_options"]))

    payload = run_network_task(_("Loading users")) do
      snapshot = @lobby.snapshot_for(row)
      next nil if snapshot == nil || !current_account.call

      client = EltenLink::Client.new
      users = if source == :contacts
        contacts = EltenLink::Contacts.list(client)
        next nil unless current_account.call
        online = EltenLink::Users.online(client).each_with_object({}) do |user, result|
          result[user.to_s.strip.downcase] = true
        end
        contacts.select { |user| online.key?(user.to_s.strip.downcase) }
      else
        EltenLink::Users.online(client)
      end
      next nil unless current_account.call
      participants = snapshot.participants
      candidates = @game_room_users.registered(users).reject do |user|
        user.to_s.casecmp(Session.name.to_s) == 0 ||
          participants.any? { |participant| participant.to_s.casecmp(user.to_s) == 0 }
      end
      [snapshot, candidates]
    end
    return if payload == nil || !current_account.call

    snapshot, candidates = payload
    if candidates.empty?
      message = source == :contacts ? _("There are no online contacts available to invite.") : _("There are no online users available to invite.")
      alert(message)
      return
    end

    selected = select_invitation_recipient(
      candidates,
      source == :contacts ? _("Invite from contacts") : _("Invite an online user")
    )
    return if selected == nil || !current_account.call

    result = run_network_task(_("Sending invitation"), ui: :none) do
      next unless current_account.call
      current = @lobby.snapshot_for(snapshot.table)
      next unless current_account.call
      next :closed if current == nil
      next :not_at_table if !current.participants.any? { |participant| participant.to_s.casecmp(Session.name.to_s) == 0 }
      next :already_here if current.participants.any? { |participant| participant.to_s.casecmp(selected.to_s) == 0 }

      created = deliver_table_invitation(current.table, selected)
      next :failed if created == nil
      next :duplicate if !created.created?

      :sent
    end

    return unless current_account.call
    case result
    when :sent
      true # The room activity announces the invitation once.
    when :failed
      alert(_("The operation could not be completed. Please try again."))
    when :duplicate
      alert(_("An invitation to this table is already pending for this user."))
    when :already_here
      alert(_("This user is already at the table."))
    when :closed, :not_at_table
      alert(_("This table is no longer available."))
    end
  end

  def select_invitation_recipient(users, header)
    selected = GameRoomUI.choose_index(header, users, program: self)
    selected.nil? ? nil : users[selected]
  end

  def deliver_invitation_response(invitation, response)
    GameRoomNotifications.deliver(self, invitation["sender"], type: "game_room.invitation_resolved", metadata: {
      "invitation_id" => invitation_row_id(invitation), "table_id" => invitation["table_id"],
      "live_session_id" => invitation["live_session_id"],
      "user" => invitation["recipient"].to_s, "response" => response
    }, expires_in: 300)
  end

  def deliver_table_invitation(table, recipient, continuation: false)
    current_account = invitation_account_guard
    return unless current_account.call
    game = game_definition(table["game"])
    return nil if game && !game.table_invitations_allowed?(game.options_from_json(table["game_options"]))
    result = @invitations.deliver(table: table, sender: Session.name, recipient: recipient) do |invitation|
      next false unless current_account.call
      invitation["__history_writer"] = GameRoomInvitationReceipts::HistoryWriter.new(
        repository: @table_activity, table: table, invitation: invitation)
      metadata = invitation_metadata(table, invitation_row_id(invitation))
      metadata["continuation"] = true if continuation
      next false unless current_account.call
      if table["private"] == true
        delivered = @transport.invite_user(table_id: @lobby.table_id(table), user: recipient, metadata: metadata)
        next false if !delivered
        grant = delivered["invitation"] if delivered.is_a?(Hash)
        expiry = delivered["expires_at"] if delivered.is_a?(Hash)
        expiry ||= grant["expires_at"] if grant.is_a?(Hash)
        expiry = GameRoomNotificationTime.integer_value?(expiry) ? expiry.to_i : 0
        raise GameRoomNetworkErrors::UnsupportedInvitation, "The server did not provide the private invitation expiration" if expiry <= GameRoomClock.now.to_i
        invitation["expires_at"] = [invitation["expires_at"], expiry].min
        metadata["expires_at"] = invitation["expires_at"]
        metadata["native_expires_at"] = expiry
        if grant.is_a?(Hash) && grant["id"].is_a?(String) && grant["generation"].is_a?(Integer)
          metadata["native_invitation_id"] = grant["id"]
          metadata["native_invitation_generation"] = grant["generation"]
        end
      end
      remaining = [metadata["expires_at"].to_i - GameRoomClock.now.to_i, 0].max
      raise GameRoomNetworkErrors::UnsupportedInvitation, "The invitation expired before delivery" if remaining <= 0
      metadata["expires_in"] = [remaining, InvitationRepository::DEFAULT_TTL].min
      next false unless current_account.call
      GameRoomNotifications.deliver(self, recipient, type: "game_room.invitation", metadata: metadata, expires_in: metadata["expires_in"])
      true
    end
    # Delivery succeeded: a later history failure must not release the duplicate
    # lock or claim that an already-delivered invitation was not sent.
    if result&.created? && current_account.call
      begin
        result.invitation["__history_writer"].record("invited")
      rescue StandardError => error
        GameRoomInvitationReceipts.retry_history(self.class, result.invitation["__history_writer"]) if GameRoomNetworkErrors.transient?(error)
        Log.warning("ELTEN Game Room invitation activity failed: #{error.class}") if defined?(Log)
      end
    end
    result
  end

  def show_pending_invitations(preferred_id: nil, mode: :accept)
    choices = load_pending_invitations
    return nil if choices == nil
    if choices.empty?
      alert(_("There are no pending invitations."))
      return nil
    end

    selected = if preferred_id.to_i > 0
      GameRoomInvitationIdentity.unique(choices, preferred_id) { |choice| choice[:invitation] }
    elsif choices.length == 1
      choices.first
    else
      select_pending_invitation(choices, mode: mode)
    end
    if selected == nil && preferred_id.to_i > 0
      alert(_("This invitation is no longer available."))
      return nil
    end
    return nil if selected == nil

    if mode == :reject
      reject_pending_invitation(selected[:invitation])
      nil
    else
      accept_pending_invitation(selected[:invitation])
    end
  end

  def load_pending_invitations
    current_account = invitation_account_guard
    result = run_network_task(_("Loading invitations")) do
      next unless current_account.call
      tables = @transport.discover_rooms(include_private: true)
      next unless current_account.call
      by_id = {}
      @invitations.pending_for(Session.name, tables: tables).map do |invitation|
        break unless current_account.call
        snapshot = by_id[invitation.table_id] ||= @lobby.discovered_snapshot_for(invitation.table)
        { invitation: invitation, snapshot: snapshot }
      end
    end
    result if current_account.call
  end

  def select_pending_invitation(choices, mode: :accept)
    return nil unless [:accept, :reject].include?(mode)
    labels = choices.map { |choice| pending_invitation_label(choice) }
    selected = GameRoomUI.choose_index(_("Invitations"), labels, program: self)
    selected.nil? ? nil : choices[selected]
  end

  def pending_invitation_label(choice)
    invitation = choice[:invitation]
    snapshot = choice[:snapshot]
    _("%{game}; %{table}; invited by %{sender}; %{count}/%{maximum}") % {
      game: game_name(snapshot.table["game"]),
      table: snapshot.table["name"].to_s,
      sender: invitation.sender,
      count: snapshot.participant_count,
      maximum: @lobby.capacity_of(snapshot.table)
    }
  end



  def accept_pending_invitation(invitation, notification_id: nil)
    allowed_account = invitation_account_guard(invitation)
    selected_invitation = invitation
    admission = -> { allowed_account.call && invitation_visible?(selected_invitation) }
    return nil unless admission.call
    acceptance = invitation_acceptance
    return nil if expire_invitation(invitation, notification_id)
    payload = run_network_task(_("Checking invitation")) do
      acceptance.lookup(invitation)
    end
    return nil if payload == nil || !admission.call

    current_invitation, snapshot, current = payload
    return nil if expire_invitation(invitation, notification_id)
    if current_invitation == nil || snapshot == nil
      revoke_invitation_notification(invitation, notification_id: notification_id)
      alert(snapshot == nil ? _("This table is no longer available.") : _("This invitation is no longer available."))
      return nil
    end
    selected_invitation = current_invitation

    return nil unless game_join_allowed?(current_invitation.table)
    return nil unless admission.call
    if snapshot.participant_count >= @lobby.capacity_of(snapshot.table) && (current == nil || @lobby.table_id(current) != invitation.table_id)
      alert(_("This table is full."))
      return nil
    end

    if current != nil && @lobby.table_id(current) == current_invitation.table_id
      connected = run_network_task(_("Accepting invitation")) do
        acceptance.reconnect(current_invitation, admission: admission)
      end
      return nil if connected.nil? || !allowed_account.call
      if connected
        alert(_("You are already at this table."))
      else
        alert(_("The real-time connection to this table could not be established. Please try again."))
      end
      return nil
    end

    if current != nil
      allowed = run_network_task(_("Checking the table members"), ui: :none) do
        table_departure_guard(current)&.call
        true
      end
      return nil unless allowed
      return nil unless admission.call
      return nil unless confirm(_("Do you want to leave your current table and join the invited table?"))
      return nil unless admission.call
    end

    outcome = run_network_task(_("Accepting invitation")) do
      acceptance.join(current_invitation, current: current, notification_id: notification_id, admission: admission)
    end
    return nil if outcome == nil || !allowed_account.call
    result = outcome.result

    if outcome.left_current
      play_game_sound("disconnect")
      forget_room_membership(current)
    end

    if result == :transport_failed
      alert(_("The real-time connection to this table could not be established. Please try again."))
      return nil
    end
    if [:table_full, :table_closed].include?(result)
      alert(result == :table_full ? _("This table is full.") : _("This table is no longer available."))
      return nil
    end

    case result.status
    when :joined, :already_here
      announce_joined_room(result.table) if result.status == :joined
      result.table
    when :full
      alert(_("This table is full."))
      nil
    when :closed
      alert(_("This table is no longer available."))
      nil
    when :already_at_another_table
      alert(_("You are already at another table."))
      nil
    end
  rescue TableJoinRejected => error
    alert(error.message) if allowed_account.call
    nil
  rescue GameRoomUseCases::AcceptInvitation::NoLongerPending
    if allowed_account.call && !expire_invitation(selected_invitation, notification_id)
      alert(_("This invitation is no longer available."))
    end
    nil
  end

  def invitation_acceptance
    membership = GameRoomUseCases::InvitationMembership.new(
      pending: method(:pending_invitations_for_table), complete: method(:complete_joined_table_invitations),
      establish: method(:establish_invited_table_transport),
      reconnect: ->(row) { [:joined, :already_here].include?(establish_invited_table_transport(row)) },
      leave: method(:leave_current_table), apply_role: method(:apply_game_join_role),
      revoke: method(:revoke_invitation_notification))
    GameRoomUseCases::AcceptInvitation.new(lobby: @lobby, transport: @transport,
      invitations: @invitations, membership: membership, user: -> { Session.name })
  end

  def invitation_account_guard(invitation = nil)
    recipient = GameRoomInvitationIdentity.row(invitation)["recipient"] if invitation
    GameRoomInvitationIdentity.account_guard(transport: @transport,
      user: -> { Session.name }, recipient: recipient)
  end

  def invitation_visible?(invitation)
    self.class.invitation_sender_allowed?(GameRoomInvitationIdentity.row(invitation)["sender"],
      tournament_match: invitation.respond_to?(:table) && invitation.table.to_h["tournament_match"].is_a?(Hash))
  end

  def expire_invitation(invitation, notification_id)
    return false if invitation.expires_at > GameRoomClock.now.to_i
    revoke_invitation_notification(invitation, notification_id: notification_id)
    alert(_("This invitation has expired."))
    true
  end

  def reject_pending_invitation(invitation, notification_id: nil)
    allowed = invitation_account_guard(invitation)
    admission = -> { allowed.call && invitation_visible?(invitation) }
    user = Session.name.to_s.dup
    return false unless admission.call
    result = run_network_task(_("Rejecting invitation")) do
      next nil unless admission.call
      tables = @transport.discover_rooms(include_private: true)
      next nil unless admission.call
      current_invitation = @invitations.pending_by_id(
        invitation,
        user,
        tables: tables
      )
      next nil unless admission.call
      next :unavailable if current_invitation == nil
      next nil unless invitation_visible?(current_invitation)

      @transport.reject_discovered_invitation(current_invitation.table) if current_invitation.table["private"] == true
      next :unavailable unless allowed.call
      @invitations.respond(current_invitation, recipient: user, response: "rejected")
      next :unavailable unless allowed.call
      revoke_invitation_notification(current_invitation, notification_id: notification_id)
      :rejected
    end
    return false unless allowed.call

    case result
    when :rejected
      true
    when :unavailable
      return false unless invitation_visible?(invitation)
      revoke_invitation_notification(invitation, notification_id: notification_id)
      alert(_("This invitation is no longer available."))
      false
    else
      false
    end
  end

  def select_notification_invitation_action
    choices = [_("Accept invitation"), _("Reject invitation")]
    selected = GameRoomUI.choose_index(_("Invitation"), choices, program: self)
    selected.nil? ? nil : [:accept, :reject][selected]
  end

  def revoke_invitation_notification(invitation_id, notification_id: nil)
    @invitation_notifications.revoke(invitation_id, notification_id: notification_id)
    true
  rescue StandardError => error
    Log.warning("ELTEN Game Room invitation notification cleanup failed: #{error.class}: #{error.message}") if defined?(Log)
    false
  end

  def revoke_table_invitation_notifications(table_id, live_session_id: nil)
    @invitation_notifications.revoke_for_table(table_id, live_session_id: live_session_id)
    true
  rescue StandardError => error
    Log.warning("ELTEN Game Room table invitation notification cleanup failed: #{error.class}: #{error.message}") if defined?(Log)
    false
  end

  def switch_to_invited_table
    return if @game_room_opening_invitations

    begin
      @game_room_opening_invitations = true
      row = show_pending_invitations
      throw(:game_room_table_switch, row) if row != nil
    ensure
      @game_room_opening_invitations = false
    end
  end

  def announce_joined_room(row)
    play_game_sound("connect")
    speak(_("You joined %{player}'s room.") % {
      player: GameRoomParticipants.display_name(@lobby.owner_of(row))
    })
    # The waiting status is the first focused field for a guest. Queue it
    # after the room confirmation instead of letting it cut that message off.
    speech_wait
  end

  def invitation_metadata(row, invitation_id)
    now = GameRoomClock.now.to_i
    metadata = {
      "kind" => "game_room_invitation",
      "invitation_id" => invitation_id,
      "table_id" => @lobby.table_id(row),
      "live_session_id" => row["__live_session_id"].to_s,
      "table_name" => row["name"].to_s,
      "game" => row["game"].to_s,
      "game_name" => game_name(row["game"]),
      "variant" => GameRoomTableVariant.payload(game_definition(row["game"]), row["game_options"]),
      "sender" => Session.name.to_s,
      "created_at" => now,
      "expires_at" => now + InvitationRepository::DEFAULT_TTL
    }
    # Presentation only; accepting still verifies the native table and binding.
    metadata["tournament_match"] = true if row["tournament_match"].is_a?(Hash)
    metadata
  end

  def invitation_row_id(row)
    (row["__id"] || row["id"]).to_i
  end

  def game_room_settings(reload: false)
    if reload || @game_room_settings == nil
      @pong_preferences = nil
      @audio_ball_preferences = nil
      @darts_preferences = nil
      @game_room_settings = self.class.read_settings_snapshot(reload: reload) { read_json("settings.json", default: DEFAULT_SETTINGS.dup) }
    end
    self.class.normalized_settings
  end

  def update_game_room_settings
    writer = self.class.instance_variable_get(:@volume_settings)
    return writer.update { |state| yield state } if writer
    snapshot = nil
    result = update_json("settings.json", default: DEFAULT_SETTINGS.dup) do |state|
      yield state
      snapshot = JSON.parse(JSON.generate(state))
      state
    end
    # Only commit after the host confirms the write. A failed save must not
    # silently enable sounds, notifications or less restrictive contact filters.
    self.class.remember_settings(snapshot)
    result
  end

  def offer_game_music
    return if @game_music_offered
    pack = self.class.game_music_pack
    return unless pack
    @game_music_offered = true
    if pack.installed?
      show_installed_game_music_notice
      return
    end
    return if game_room_settings["game_music_offered"] == true
    download = false
    confirm(GameRoomContent.utf8(_("Would you like to download the optional game soundtracks (about 84 MB)?"))) { download = true }
    update_game_room_settings { |state| state["game_music_offered"] = true }
    download_game_music if download
  rescue IOError, SystemCallError => error
    Log.warning("Game soundtrack offer: #{error.class}: #{error.message}") if defined?(Log)
  end

  def show_installed_game_music_notice
    return if @game_music_notice_shown || !self.class.game_music_pack&.installed?

    settings = game_room_settings
    return if settings["game_music_enable_notice_seen"] == true

    # Installed soundtracks used to play by default, even without a saved checkbox value.
    if settings["downloaded_game_music"] != false && !GameRoomPreferences.music_enabled?(settings)
      alert(GameRoomContent.utf8(_("Music in Power Games is now off by default. To turn it back on, press Shift+F7 or use Settings, under Sounds.")))
    end
    remember_game_music_notice
  rescue IOError, SystemCallError => error
    Log.warning("Game soundtrack notice: #{error.class}: #{error.message}") if defined?(Log)
  end

  def remember_game_music_notice
    return if @game_music_notice_shown || game_room_settings["game_music_enable_notice_seen"] == true

    @game_music_notice_shown = true
    update_game_room_settings do |state|
      state.delete("downloaded_game_music")
      state["game_music_enable_notice_seen"] = true
    end
  rescue IOError, SystemCallError => error
    Log.warning("Game soundtrack notice: #{error.class}: #{error.message}") if defined?(Log)
  end

  def download_game_music
    pack = self.class.game_music_pack
    title = GameRoomContent.utf8(_("Download game soundtracks"))
    result = EltenAPI::Tasks.run(title: title, cancellable: true, timeout: 300, show_after: 0.3) do |progress, token|
      pack.install(progress, token)
    end
    return unless result
    background_music.update(retry_failed: true)
    alert(GameRoomContent.utf8(_("Game soundtracks are ready. You can turn on music in Settings, under Sounds, or with Shift+F7.")))
    remember_game_music_notice
  rescue EltenAPI::Tasks::Cancelled
    nil
  rescue StandardError, LoadError => error
    Log.warning("Game soundtrack download: #{error.class}: #{error.message}") if defined?(Log)
    alert(GameRoomContent.utf8(_("The game soundtracks could not be downloaded. You can try again in Sound settings.")))
  end

  def remove_game_music
    pack = self.class.game_music_pack
    title = GameRoomContent.utf8(_("Remove downloaded game soundtracks"))
    background_music.without_downloaded_tracks(owned_file: pack.method(:owns_track?)) do
      EltenAPI::Tasks.run(title: title, cancellable: false, show_after: 0.3) { pack.remove }
    end
  rescue StandardError => error
    Log.warning("Game soundtrack removal: #{error.class}: #{error.message}") if defined?(Log)
    alert(GameRoomContent.utf8(_("The downloaded game soundtracks could not be removed.")))
  end

  def pong_preferences
    @pong_preferences ||= GameRoomPong::Preferences.normalize(game_room_settings['pong']).freeze
  end

  def show_krowa_settings
    client = game_definition("krowa").build_client(self, **game_local_services)
    client.show_settings
  ensure
    client&.close
  end

  def save_personal_game_settings(&change)
    update_game_room_settings(&change)
    true
  rescue IOError, SystemCallError
    alert(_("Local settings could not be saved."))
    false
  end

  def toggle_scrabble_draft_speech
    enabled = game_room_settings['scrabble_draft_speech'] != true
    if save_personal_game_settings { |settings| settings['scrabble_draft_speech'] = enabled }
      speak(enabled ? _("Announcements of placed and removed letters enabled.") : _("Announcements of placed and removed letters disabled."))
    end
    :keep_focus # No dialog was opened: refocusing would cut off the state announcement.
  end

  def toggle_compact_trick_speech
    enabled = !game_room_settings['compact_trick_speech']
    if save_personal_game_settings { |settings| settings['compact_trick_speech'] = enabled }
      speak(enabled ? _('Short card announcements on.') : _('Short card announcements off.'))
    end
    :keep_focus
  end

  def show_typing_settings
    client = game_definition('mania_pisania').build_client(self, **game_local_services)
    client.show_settings
  ensure
    client&.close
  end

  def show_pong_settings(tick: nil, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    # The fast entry point is deliberately local: no notification preferences,
    # contacts, or table requests are loaded while opening or saving this panel.
    updated = GameRoomPong::Settings.new(pong_preferences, program: self, tick: tick, clock: clock).wait
    return unless updated
    return unless save_personal_game_settings do |state|
      state['pong'] = updated
      state
    end
    @game_room_settings = game_room_settings.merge('pong' => updated)
    @pong_preferences = updated.freeze
  end

  def audio_ball_preferences
    @audio_ball_preferences ||= GameRoomAudioBall::Preferences.normalize(game_room_settings['audio_ball']).freeze
  end

  def show_audio_ball_settings(tick: nil, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    updated = GameRoomAudioBall::Settings.new(audio_ball_preferences, program: self, tick: tick, clock: clock).wait
    return unless updated
    return unless save_personal_game_settings do |state|
      state['audio_ball'] = updated
      state
    end
    @game_room_settings = game_room_settings.merge('audio_ball' => updated)
    @audio_ball_preferences = updated.freeze
  end

  def deathmatch_preferences
    stored = game_room_settings['deathmatch'].to_h
    # This unreleased controls revision intentionally replaces the previous
    # test defaults once. Saving the new delay preserves later custom choices.
    stored = stored.merge(GameRoomDeathmatch::TurnSettings::DEFAULTS) unless stored.key?('turn_hold_delay_ms')
    GameRoomDeathmatch::Preferences.normalize(stored)
  end

  def additional_deathmatch_settings_sections(_settings); []; end

  def show_deathmatch_settings(tick: nil, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    sections = additional_deathmatch_settings_sections(game_room_settings)
    updated = GameRoomDeathmatch::Settings.new(deathmatch_preferences, hrtf: deathmatch_hrtf?,
      program: self, tick: tick, clock: clock,
      additional_sections: sections).wait
    return unless updated
    return unless sections.all?(&:apply)
    changes = updated.fetch(:additional_settings, {}).merge('deathmatch' => updated.fetch(:preferences),
      'deathmatch_hrtf' => updated.fetch(:hrtf))
    update_game_room_settings do |state|
      state.merge!(changes)
    end
    @game_room_settings = game_room_settings.merge(changes)
  end

  def darts_preferences
    account = GameRoomDarts::Preferences.current_account
    raw = game_room_settings['darts']
    if !@darts_preferences || @darts_preferences_account != account || !@darts_preferences_source.equal?(raw)
      @darts_preferences = GameRoomDarts::Preferences.for_account(raw, account).freeze
      @darts_preferences_account, @darts_preferences_source = account, raw
    end
    @darts_preferences
  end

  def remember_darts_unlock(difficulty, account: Session.name)
    return false if account.to_s.empty? || !GameRoomParticipants.same?(account, Session.name)
    shown = darts_preferences['unlocked_difficulty']
    return false if GameRoomDarts::Difficulty.highest(shown, difficulty) == shown

    advanced = false
    update_game_room_settings do |state|
      if GameRoomParticipants.same?(account, Session.name)
        current = GameRoomDarts::Preferences.for_account(state['darts'], account)
        highest = GameRoomDarts::Difficulty.highest(current['unlocked_difficulty'], difficulty)
        advanced = highest != current['unlocked_difficulty']
        if advanced
          state['darts'] = GameRoomDarts::Preferences.normalize(state['darts']).merge(
            'unlocked_account'=>current['unlocked_account'], 'unlocked_difficulty'=>highest)
        end
      end
      state
    end
    advanced
  end

  def show_darts_settings(tick: nil, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    account = GameRoomDarts::Preferences.current_account
    valid = GameRoomUI.login_scope(self)
    outcome = GameRoomDarts::Settings.new(darts_preferences, program: self, tick: tick, clock: clock, valid: valid,
      unavailable: -> { server_feature_unavailable_message(:rankings) },
      withdraw: -> { valid.call && self.class.darts_rankings_service&.withdraw_public_records == true }).wait
    return unless outcome && valid.call
    return unless save_personal_game_settings do |state|
      if valid.call
        state['darts'] = GameRoomDarts::Preferences.normalize(state['darts']).merge(outcome.values, 'sharing_account'=>account)
      end
      state
    end
    if outcome.publish_saved && valid.call
      service = self.class.darts_rankings_service
      queued = service && EltenAPI::Tasks.run(title: _('Loading Darts ranking'), cancellable: false, show_after: 2) do |_progress, token|
        valid.call && service.publish_saved_records(token)
      end
      return unless valid.call
      if queued
        alert(_('Publication of your saved personal Darts records has been queued.'))
      else
        alert(server_feature_unavailable_message(:rankings) || _('Could not queue publication of your saved personal Darts records.'))
      end
    end
    true
  end

  def build_widget_control
    initialize_services
    return @widget_control if @widget_control
    @widget_control = GameRoomWidget::TableList.new(
      program: self,
      loader: -> { load_widget_table_snapshots },
      opener: ->(snapshot) { launch_game_room_entry(:open_widget_table, snapshot) },
      on_visit: -> { record_statistics_visit },
      creator: ->(slot) { launch_game_room_entry(:create_table_from_widget, slot) },
      presets: -> { game_room_settings["table_presets"] },
      invitations: -> { launch_game_room_entry(:accept_invitation_from_widget) },
      tournaments: -> { launch_game_room_entry(:open_tournaments_from_widget) },
      tournament_browser: -> { launch_game_room_entry(:open_tournament_browser_from_widget) },
      roster: ->(snapshot) { @lobby.discovered_roster(snapshot) },
      table_options: ->(snapshot) { @lobby.discovered_options(snapshot) },
      description: ->(snapshot) { game_lobby_label(snapshot.table["game"]) },
      game_for: ->(id) { game_definition(id) },
      labeler: ->(snapshot) { widget_table_label(snapshot) },
      manual_refresh: lambda {
        self.class.contacts_cache.snapshot(force: true) if game_room_settings["widget_contacts_only"]
      },
      id_for: method(:table_preview_key),
      foreground: ->(&operation) { run_network_task(_("Loading Power Games tables"), silent: true, announce_access: false, &operation) },
      active: -> { widget_active? }
    )
    self.class.manage(@widget_control) if self.class.respond_to?(:manage)
    @widget_control
  end

  def widget_active?
    scene = @widget_host_scene
    return false if scene == nil || !$scene.equal?(scene)
    return false if defined?(EltenWindow) && (!EltenWindow.active_or_child? || EltenWindow.minimized?)
    # Source-inspected host method returns the current extension control. Do
    # not reach into a scene's instance variables or replace its main loop.
    scene.respond_to?(:program_main_tab_control) && scene.program_main_tab_control.equal?(@widget_control)
  rescue StandardError
    false
  end

  def load_widget_table_snapshots
    initialize_services
    settings = game_room_settings
    allowed_games = settings["widget_games"].to_a.map(&:to_s)
    contact_cache = self.class.contacts_cache if settings["widget_contacts_only"] == true
    return GameRoomWidget.loading_contacts if contact_cache && contact_cache.snapshot.nil?
    show_unavailable = settings["widget_show_unavailable"] == true
    # Tab entry uses the original host task before native focus reads the
    # result. Five-second/R refreshes use the finite background worker instead.
    @transport.start
    snapshots = @lobby.open_table_snapshots(hide_inactive: true)
    return nil if snapshots == nil

    rows = snapshots.select do |snapshot|
      allowed_games.include?(snapshot.table["game"].to_s) && (show_unavailable || widget_table_available?(snapshot))
    end
    contact_cache ? GameRoomWidget::ContactRows.new(rows, contact_cache, @lobby.method(:owner_of)) : rows
  end

  def widget_table_available?(snapshot)
    row = snapshot.table
    return true if GameRoomParticipants.same?(@lobby.owner_of(row), Session.name)
    return true if snapshot.members.to_a.any? { |member| GameRoomParticipants.same?(member, Session.name) }

    discovered = row["__discovered_session"]
    !discovered.respond_to?(:can_join?) || discovered.can_join?
  end

  def table_preview_key(snapshot)
    row = snapshot.table
    "#{@lobby.table_id(row)}:#{row['__live_session_id']}"
  end

  def widget_table_label(snapshot)
    row = snapshot.table
    label = GameRoomContent.utf8(_("%{game}, %{table}")) % {
      game: GameRoomContent.utf8(game_name(row["game"])),
      table: table_join_label(snapshot)
    }
    widget_table_available?(snapshot) ? label : _("%{table}, unavailable") % { table: label }
  end

  def open_widget_table(snapshot)
    prepare_widget_program

    result = join_table_snapshot(snapshot)
    return if result == nil
    if result == :transport_failed
      alert(_("The real-time connection to this table could not be established. Please try again."))
      return
    end

    case result.status
    when :joined, :already_here
      announce_joined_room(result.table) if result.status == :joined
      show_table_screen(result.table)
    when :already_at_another_table
      alert(_("You are already at another table."))
      show_table_screen(result.table)
    when :full
      alert(_("This table is full."))
    when :closed
      alert(_("This table is no longer available."))
    end
  end

  def prepare_widget_program
    initialize_services
    if @widget_program_prepared != true
      check_server_table_access
      run_network_task(_("Connecting to Elten"), silent: true) do
        @transport.start
        register_game_room_user
      end
      @widget_program_prepared = true
    end
    record_statistics_visit
  end

  def create_table_from_widget(slot = nil)
    return alert(_("You are already at another table.")) if @table_network_view

    if slot == nil
      prepare_widget_program
      show_create_table
      return
    end
    return unless slot.is_a?(Integer) && slot.between?(0, GameRoomTablePresets::COUNT - 1)

    entry = GameRoomTablePresets.slots(game_room_settings["table_presets"])[slot]
    unless entry
      alert(_("No table preset is assigned to this shortcut."))
      return
    end
    game = game_definition(entry["game"])
    unless GameRoomTablePresets.valid?(entry, game)
      alert(_("This preset needs updating. Check its game and options before creating a table."))
      entry = edit_table_preset(entry)
      return unless entry
      begin
        save_table_preset(slot, entry)
      rescue IOError, SystemCallError
        return alert(_("The shortcut could not be saved. Please try again."))
      end
      game = game_definition(entry["game"])
    end
    prepare_widget_program
    create_configured_table(game, game_options: entry.fetch("options"), private_table: entry.fetch("private_table"))
  end

  def accept_invitation_from_widget
    prepare_widget_program
    # Share Ctrl+J's picker, admission checks and notification cleanup. Only
    # the outer UI entry differs on ELTEN's main-screen widget.
    row = catch(:game_room_table_switch) do
      switch_to_invited_table
      nil
    end
    run_program_interface(row) if row != nil
  end

  def edit_table_preset(entry)
    # Always offer a game choice, also when repairing a preset for a game
    # removed by an update. Editing never creates or modifies a live table.
    game_id = select_game(_("Choose a game for the preset"), GAME_REGISTRY.ids)
    return unless game_id
    game = game_definition(game_id)
    previous = entry.is_a?(Hash) && entry["game"] == game_id ? entry : {}
    initial = previous["options"]
    if initial.is_a?(Hash) && !GameRoomOptionValues.normalizable_options?(initial)
      initial = initial.except(GameRoomTeams::OPTION_KEY, GameRoomTeams::PLAYERS_KEY)
    end
    configuration = configure_game_options(game,
      initial_options: initial.is_a?(Hash) ? game.table_preset_options(initial) : game.table_creation_options,
      initial_private_table: previous["private_table"],
      submit_label: _("Save preset"), creating_table: true)
    return unless configuration
    # The options confirmation is the final step; no separate naming dialog.
    GameRoomTablePresets.build(game, configuration, name: game.name)
  end

  def save_table_preset(slot, entry)
    raise ArgumentError, 'Unknown table shortcut' unless slot.is_a?(Integer) && slot.between?(0, GameRoomTablePresets::COUNT - 1)
    # One local write only on explicit editing, never while navigating the widget.
    update_game_room_settings do |state|
      slots = GameRoomTablePresets.slots(state["table_presets"])
      slots[slot] = entry
      state["table_presets"] = slots
      state
    end
    @game_room_settings = nil
  end

  def show_settings
    login = GameRoomLogin.capture(self.class)
    valid = -> { login.active?(self.class) }
    settings = game_room_settings(reload: true)
    # Only subscriptions need the server. A denied, failed or cancelled read
    # must not block local preferences or turn unknown subscriptions into [].
    preferences_loader = nil
    unless current_server_tables && !current_server_tables.available?
      self.class.table_watch_start(refresh: true)
      preferences_loader = -> { self.class.table_watch_preferences_snapshot }
    end
    games = GAME_REGISTRY.ids.map do |game_id|
      { id: game_id, name: game_name(game_id), spatial_audio: GAME_REGISTRY.build(game_id).player_spatial_audio? }
    end
    screen = GameRoomScreens::Settings.new(settings, games: games, program: self, valid: valid,
      table_watch_available: false, table_watch_loader: preferences_loader,
      table_watch_unavailable: -> { server_feature_unavailable_message(:subscriptions) },
      preset_editor: ->(entry) { edit_table_preset(entry) },
      preset_writer: ->(slot, entry) { save_table_preset(slot, entry) }, music_pack: self.class.game_music_pack,
      change_music_pack: ->(installed) { installed ? remove_game_music : download_game_music })
    updated = screen.wait
    return if updated == nil || !valid.call

    subscriptions = save_changed_table_subscriptions(screen.table_watch_baseline, updated["table_watch_games"], login)
    return unless valid.call
    updated = updated.reject { |key, _value| %w[table_watch_games table_presets].include?(key) }

    normalized = GameRoomPreferences.normalize(updated, GAME_REGISTRY.ids)
    begin
      update_game_room_settings do |state|
        GameRoomPreferences.apply_form_edits!(state, settings, normalized, GAME_REGISTRY.ids)
      end
    rescue IOError, SystemCallError
      message = _("Local settings could not be saved.")
      message += " " + _("New-table notification subscriptions were saved.") if subscriptions == :saved
      message += " " + _("New-table notification subscriptions could not be saved.") if subscriptions == :failed
      return alert(message)
    end
    @game_room_settings = nil
    @pong_preferences = nil
    background_music.update(retry_failed: true)
    self.class.contacts_settings_changed(self.class.normalized_settings)
    Programs::Extensions.refresh_ui if defined?(Programs::Extensions) && Programs::Extensions.respond_to?(:refresh_ui)
    language_changed = GameRoomLocalization.normalize_settings(settings) != GameRoomLocalization.normalize_settings(normalized)
    if subscriptions == :failed
      message = _("Local settings saved. New-table notification subscriptions could not be saved.")
      message += " " + _("Close ELTEN completely and start it again to apply the interface language preferences. Restarting with F12 does not reload Power Games.") if language_changed
      alert(message)
    elsif language_changed
      alert(_("Settings saved. Close ELTEN completely and start it again to apply the interface language preferences. Restarting with F12 does not reload Power Games."))
    else
      alert(_("Settings saved."))
    end
  end

  def save_changed_table_subscriptions(baseline, selected, login)
    return :unchanged if baseline.nil? || selected.to_a.sort == baseline.sort
    saved = run_network_task(_("Saving notification settings"), silent: true) do
      next unless login.active?(self.class)
      self.class.table_watch_repository(login).save(login.user, selected)
    end
    return :failed if saved.nil? || !login.active?(self.class)
    self.class.table_watch_set_games(saved)
    :saved
  rescue GameRoomLogin::Changed
    :failed
  end

  def open_new_table_notification(notification)
    record_statistics_visit
    receiver = self.class.table_watch_receiver
    initialize_services
    result = run_network_task(_("Checking table")) do
      @transport.start
      if receiver.visible?(notification) && (metadata = receiver.data(notification))
        [metadata, @lobby.open_table_snapshots(game: metadata["game"])]
      else
        [nil, nil]
      end
    end
    return true if result == nil
    metadata, rows = result
    unless metadata && receiver.visible?(notification)
      alert(_("This table announcement has expired or is no longer available."))
      return true
    end
    snapshot = rows.find do |candidate|
      row = candidate.table
      row["__id"].to_i == metadata["table_id"] && row["__live_session_id"] == metadata["live_session_id"] &&
        row["owner"].to_s.casecmp?(notification.sender.to_s) && row["private"] != true &&
        row["status"].to_s == "waiting" && row["resume_save_id"].to_s.empty?
    end
    if snapshot
      open_widget_table(snapshot)
    else
      receiver.resolve(metadata["live_session_id"])
      alert(_("This table is no longer available."))
    end
    true
  end

  def run_network_task(title, ui: nil, silent: false, announce_access: true, with_cancellation: false, &operation)
    view = @table_network_view
    layout = view && view[:layout]
    client = layout&.game_client if layout&.binding_generation.to_i > 0
    task = GameRoomNetworkTask.new
    result = task.run(title, layout: layout, table_id: view&.dig(:table_id),
      ui: ui, client: client, chat_admission: view&.dig(:chat_sends) != nil, with_cancellation: with_cancellation, &operation)
    announce_server_table_access if announce_access
    result
  rescue EltenAPI::Tasks::Cancelled
    layout&.computer_changes&.clear
    view&.dig(:synchronizer)&.request_recovery!(delay: GameRoomSync::ERROR_BACKOFF)
    nil
  rescue StandardError => error
    raise if !GameRoomNetworkErrors.expected?(error)

    layout&.computer_changes&.clear
    Log.warning("ELTEN Game Room network operation failed: #{error.class}: #{error.message}")
    if @server_tables&.last_error.equal?(error)
      announce_server_table_access if announce_access
    else
      alert(_("The operation could not be completed. Please try again.")) if !silent
    end
    nil
  ensure
    task&.close
  end

  def register_game_room_user
    return if !@server_tables.available?

    @game_room_users.register(
      username: Session.name,
      version: GAME_ROOM_VERSION,
      build_id: GAME_ROOM_BUILD_ID,
      capabilities: GAME_ROOM_CAPABILITIES
    )
  rescue EltenLink::Error => error
    Log.warning("ELTEN Game Room user registration failed: #{error.class}: #{error.message}") if defined?(Log)
    nil
  end

  def activate_table_transport(row)
    return false if row == nil

    @transport.activate_table(
      table_id: @lobby.table_id(row),
      owner: @lobby.owner_of(row),
      capacity: @lobby.capacity_of(row),
      user: Session.name
    )
  end

  def establish_table_transport(row, invitation_id: nil, bootstrap: false)
    return false if row == nil

    @transport.establish_membership(
      table_id: @lobby.table_id(row),
      owner: @lobby.owner_of(row),
      capacity: @lobby.capacity_of(row),
      user: Session.name,
      invitation_id: invitation_id,
      bootstrap: bootstrap,
      table: row,
      timeout: 10.0
    )
  end

  def establish_invited_table_transport(row, &admission)
    allowed = invitation_account_guard
    user = Session.name.to_s.dup
    return :closed unless allowed.call
    attach_tournament_table_on_worker(row)
    return :closed unless allowed.call
    @transport.establish_membership_status(table_id: @lobby.table_id(row), owner: @lobby.owner_of(row),
      capacity: @lobby.capacity_of(row), user: user, table: row) do |token, joined_table|
      # The owner can change variants while the guest confirms a switch.
      # Refuse inside admission so the store releases only this new visit.
      error = table_join_error(joined_table, user) if joined_table
      raise TableJoinRejected, error if error
      admission&.call(token)
    end
  end

  def missing_live_session_members(snapshot)
    connected = @transport.connected_users(@lobby.table_id(snapshot.table))
    return [] if connected == nil

    snapshot.members.reject do |member|
      connected.any? { |user| GameRoomParticipants.same?(user, member) }
    end
  end

  def ordered_game_ids(snapshots)
    available = snapshots.map { |snapshot| snapshot.table["game"].to_s }.uniq
    language = GameRoomLocalization.primary_language
    available.sort_by { |id| [GameRoomGames::Registry.sort_key(game_name(id), language: language), id] }
  end

  def game_lobby_label(game_id)
    name = GameRoomContent.utf8(game_name(game_id))
    description = GameRoomContent.utf8(game_definition(game_id)&.short_description.to_s)
    description.empty? ? name : "#{name}. #{description}"
  end

  def table_join_label(snapshot)
    label = GameRoomContent.utf8(_("%{owner}, %{count}/%{maximum}, %{status}")) % {
      owner: GameRoomContent.utf8(@lobby.owner_of(snapshot.table)),
      count: snapshot.participant_count, maximum: @lobby.capacity_of(snapshot.table),
      status: table_status_label(snapshot.table)
    }
    game = game_definition(snapshot.table["game"])
    variant = GameRoomTableVariant.text(game, GameRoomTableVariant.payload(game, snapshot.table["game_options"]))
    label = "#{label}, #{variant}" unless variant.empty?
    snapshot.table["tournament_match"].is_a?(Hash) ? "#{GameRoomContent.utf8(_("Tournament match"))}, #{label}" : label
  end

  def table_display_name(row)
    row["tournament_match"].is_a?(Hash) ? _("Tournament match") : row["name"].to_s
  end

  def table_header(snapshot)
    row = snapshot.table
    label = _("Users at the table. %{status}; %{name}; %{game}; host: %{owner}; %{count}/%{maximum}") % {
      status: table_status_label(row),
      name: table_display_name(row),
      game: game_name(row["game"]),
      owner: @lobby.owner_of(row),
      count: snapshot.participant_count,
      maximum: @lobby.capacity_of(row)
    }
    summary = game_options_summary(row)
    summary.empty? ? label : "#{label}; #{summary}"
  end

  def announce_table_options(game, row)
    return if game == nil || row == nil

    if row["game_options"].to_s.empty?
      speak(_("The settings of this table are not available."))
    else
      speak(game.table_options_announcement(game.options_from_json(row["game_options"])))
    end
  end

  def game_options_summary(row)
    game = game_definition(row["game"])
    return "" if game == nil

    game.combined_options_summary(game.options_from_json(row["game_options"]))
  end

  def room_history_items(state, room_activity = [])
    room_history_entries(state, room_activity).map(&:text)
  end

  def room_history_entries(state, room_activity = [])
    replay = state.replay
    game_events = replay == nil ? [] : replay.accepted_events
    @table_activity.merged_history_entries(
      game_entries: state.history,
      game_events: game_events,
      activity_entries: room_activity,
      game_name: ->(id) { game_name(id) }
    )
  end

  def announce_new_table_activity(entries, after_id:, covered: false)
    newest_id, fresh = TableActivityRepository.after_cursor(entries, after_id)
    fresh.each do |entry|
      next if entry.kind == "chat" && GameRoomParticipants.same?(entry.actor, Session.name)

      GameRoomSounds.table_activity(self, entry, viewer: Session.name)
      text = @table_activity.text_for(entry, game_name: ->(id) { game_name(id) }, global: false)
      if !text.to_s.empty? && GameRoomBackgroundPolicy.speech?(self, covered: covered)
        speak(text, stop: false, break_sequence: false)
      end
    end
    newest_id
  end

  def room_user_rows(state)
    source = state.active? ? state.session["options"] : state.room.table["game_options"]
    options = state.game&.options_from_json(source)
    RoomPresentation.game_users(
      room: state.room, game: state.game, replay: state.waiting? ? nil : state.replay,
      players: state.waiting? ? [] : state.players, owner: @lobby.owner_of(state.room.table), options: options
    )
  end

  def table_status_label(row)
    @lobby.playing?(row) ? _("game in progress") : _("open")
  end

  def start_new_game(row, state: nil)
    state ||= load_room_state(row, title: _("Checking the table before starting"))
    return if state == nil

    row = state.room.table
    owner = @lobby.owner_of(row)
    if !GameRoomParticipants.same?(owner, Session.name)
      alert(_("Only the table master may start a game."))
      return
    end
    if state.active?
      alert(_("A game has already started. Opening the current game."))
      return state.session
    end
    if legacy_table?(row)
      alert(_("To use the new game rules, create a table in Power Games. All players need version 2.0 or later."))
      return
    end

    return resume_saved_game_at_table(row, state) if state.session == nil && !row["resume_save_id"].to_s.empty?

    game = state.game || game_definition(row["game"])
    if game == nil
      alert(_("This game is not supported by this version of Power Games."))
      return
    end

    participants = state.room.game_participants
    options = game.game_start_options(game.options_from_json(row["game_options"]),
      players: participants, fixed: row["tournament_match"].is_a?(Hash))
    options_error = game.validation_error(options, player_count: participants.length)
    # A variant can require a narrower roster than the game's general limits.
    # Keep its explanation and show who is actually signed up to play.
    if !valid_player_count?(game, participants.length)
      options_error ||= invalid_player_count_message(game, participants.length)
    end
    if options_error != nil
      alert_start_error(options_error, participants)
      return
    end

    if game.team_assignment(options, players: participants) && !game.prepared_team_assignment(options, players: participants)
      change_table_teams(row, state: state)
      # Accept saves only the team choice. Start remains an explicit room action.
      return nil
    end

    refreshed_room = run_network_task(_("Checking the table members")) { @lobby.snapshot_for(row, force: true) }
    return if refreshed_room == nil
    if @lobby.playing?(refreshed_room.table)
      refreshed = load_room_state(refreshed_room.table, title: _("Opening the current game"))
      return if refreshed == nil || !refreshed.active?

      alert(_("A game has already started. Opening the current game."))
      return refreshed.session
    end
    latest_participants = refreshed_room.game_participants
    unless GameRoomParticipants.same?(@lobby.owner_of(refreshed_room.table), Session.name) &&
        row["game_options"].to_s == refreshed_room.table["game_options"].to_s
      alert(_("The table changed while you were editing. Open its settings again."))
      return
    end
    if !same_participant_order?(participants, latest_participants)
      alert(_("The users at the table changed while teams were being selected. Please start again."))
      return
    end
    missing_live_members = missing_live_session_members(refreshed_room)
    if !missing_live_members.empty?
      alert(
        _("The game cannot start until these players join the real-time session: %{players}.") % {
          players: missing_live_members.map { |player| GameRoomParticipants.display_name(player) }.join(", ")
        }
      )
      return
    end
    row = refreshed_room.table
    if (error = table_setup_error(game, options, refreshed_room))
      alert(error)
      return
    end

    start_prepared_game(row, state: state, game: game, participants: participants,
      options: options, refreshed_room: refreshed_room)
  rescue GameRoomLiveSessionStore::StartRosterChanged => error
    alert_missing_start_players(error.missing)
    nil
  rescue GameRoomLiveSessionStore::StartOwnerChanged
    alert(_("Only the table master may start a game."))
    nil
  rescue GameRoomTournaments::OrdinaryMatchService::Blocked => error
    alert(_("Tournament table operation blocked: %{reason}")%{reason:error.code})
    nil
  rescue GameRoomTournaments::Publication::Invalid => error
    message = tournament_match_time_notice(error.code)
    raise unless message
    alert(message)
    nil
  end

  def start_prepared_game(row, state:, game:, participants:, options:, refreshed_room:)
    previous_id = state.session_id(@games)
    statistics_service = self.class.statistics_service
    result = run_network_task(_("Starting game")) do
      services = game_local_services
      user = Session.name
      error = game.start_preflight_error(self, table: row, players: participants, options: options, user: user, **services)
      next [:start_error, error] if error
      reserved={}
      @ordinary_tournament_services&.values&.each{|service|reserved.merge!(service.start_parameters(row,players:participants,options:options)) if service}
      guard = game.build_start_guard(self, user: user, **services)
      if guard != nil
        consumed = guard.consume(options) do
          # A daily start may have waited for the server to assign a word.
          # Recheck the visit before spending the account's one attempt.
          fresh = @lobby.snapshot_for(row, force: true)
          if fresh && GameRoomParticipants.same?(user, Session.name) &&
              GameRoomParticipants.same?(@lobby.owner_of(fresh.table), user) &&
              fresh.table["game_options"].to_s == row["game_options"].to_s &&
              same_participant_order?(fresh.game_participants, participants)
            table_setup_error(game, options, fresh)
          else
            _("The table changed while you were editing. Open its settings again.")
          end
        end
        next [:start_error, consumed] unless consumed == true
      end
      started = @games.start_session(
        table: row,
        game: game.id,
        players: participants,
        options: JSON.generate(options),
        recipients: refreshed_room.members,
        expected_previous_session_id: previous_id,
        **reserved
      )
      record_statistics_start(started, game, service: statistics_service) if started != nil
      @lobby.set_game_active(row, true, snapshot: refreshed_room) if started != nil
      started
    end
    if result.is_a?(Array) && result.first == :start_error
      alert(result.last)
      return nil
    end
    result
  end

  def alert_missing_start_players(missing)
    names = missing.map { |player| GameRoomParticipants.display_name(player) }.join(", ")
    alert(_("Waiting for these players: %{players}.") % { players: names })
  end

  def alert_start_error(error, participants)
    players = participants.map { |person| GameRoomParticipants.display_name(person) }.join(", ")
    players = _("None") if players.empty?
    alert("#{error}\n#{_("Players: %{players}.") % {players: players}}")
  end

  def table_start_label(state)
    return _("Resume game") if state.session == nil && !state.room.table["resume_save_id"].to_s.empty?
    game = state.game
    players = state.room.game_participants
    if game
      options = game.options_for_team_roster(game.options_from_json(state.room.table["game_options"]), players: players)
      if game.team_assignment(options, players: players) && !game.prepared_team_assignment(options, players: players)
        return _("Choose teams")
      end
    end
    _("Start game")
  end

  def configure_team_assignment(game, options, participants)
    assignment = game.team_assignment(options, players: participants)
    return options if assignment == nil

    player_index = 0
    loop do
      player_index = [[player_index, 0].max, assignment.players.length - 1].min
      players = GameRoomScreens::TeamList.new(assignment, index: player_index)
      change_button = Button.new(_("Change team"))
      automatic_button = Button.new(_("Choose teams randomly"))
      start_button = Button.new(_("Accept teams"))
      cancel_button = Button.new(_("Cancel"))
      form = GameRoomUI::Form.new(
        [players, automatic_button, start_button, change_button, cancel_button],
        program: self,
        quiet: true
      )
      form.accept_button = change_button
      form.cancel_button = cancel_button
      form.hide(change_button)
      form.hide(cancel_button)
      action = nil
      change_button.on(:press) do
        player_index = players.index.to_i
        action = :change
        form.resume
      end
      automatic_button.on(:press) do
        player_index = players.index.to_i
        action = :automatic
        form.resume
      end
      start_button.on(:press) do
        error = assignment.validation_error
        if error == nil
          action = :start
          form.resume
        else
          alert(error)
        end
      end
      cancel_button.on(:press) do
        action = :cancel
        form.resume
      end
      form.wait

      case action
      when :change
        selected = choose_team(assignment, assignment.seats[player_index])
        assignment.assign(player_index, selected) if selected != nil
      when :automatic
        assignment.randomize
      when :start
        return game.with_team_assignment(options, players: participants, seats: assignment.seats_for(participants))
      when :cancel
        return nil
      end
    end
  end

  def choose_team(assignment, current)
    labels = Array.new(assignment.team_count) { |index| _("Team %{team}") % { team: index + 1 } }
    GameRoomUI.choose_index(_("Choose a team"), labels, program: self, index: current)
  end

  def change_table_teams(table, state: nil)
    state ||= load_room_state(table, title: _("Updating table"), force: true)
    return false unless editable_table_state?(state)
    game = state.game
    participants = state.room.game_participants
    previous = state.room.table["game_options"].to_s
    options = game.options_for_team_roster(game.options_from_json(previous), players: participants)
    return false unless game.team_assignment(options, players: participants)
    selected = configure_team_assignment(game, options, participants)
    return false unless selected
    current = load_room_state(table, title: _("Updating table"), force: true)
    unless editable_table_state?(current) && current.session_id(@games) == state.session_id(@games) &&
        current.room.table["game_options"].to_s == previous &&
        same_participant_order?(participants, current.room.game_participants)
      alert(_("The users at the table changed while teams were being selected. Please start again."))
      return false
    end
    error = game.validation_error(selected, player_count: participants.length)
    if error
      alert(error)
      return false
    end
    result = run_network_task(_("Saving teams")) do
      @transport.change_game_options(table: current.room.table, options: JSON.generate(selected),
        expected_options: previous, expected_session_id: current.session_id(@games))
    end
    alert(_("The table changed while you were editing. Open its settings again.")) if result == false
    result == true
  end

  def same_participant_order?(first, second)
    left = GameRoomParticipants.unique(first)
    right = GameRoomParticipants.unique(second)
    left.length == right.length && left.each_with_index.all? do |participant, index|
      GameRoomParticipants.same?(participant, right[index])
    end
  end

  def load_room_state(row, title:, synchronizer: nil, ui: nil, force: false)
    return :unavailable if synchronizer != nil && synchronizer.waiting?

    statistics_service = self.class.statistics_service
    statistics_viewer = Session.name.to_s.dup.freeze
    observation_current = GameRoomUI.login_scope(self, user: statistics_viewer)
    payload = run_network_task(title, ui: ui) do
      operation = lambda do
        room = force ? @lobby.snapshot_for(row, force: true) : @lobby.snapshot_for(row)
        if room == nil
          [nil, nil, []]
        else
          session = force ? @games.session_for_table(room.table, force: true) : @games.session_for_table(room.table)
          [
            room,
            session == nil ? nil : @games.snapshot_for(session, force_events: force),
            @table_activity.entries_for(room.table, viewer: Session.name)
          ]
        end
      end
      synchronizer == nil ? operation.call : synchronizer.synchronize(&operation)
    end
    if payload == nil
      return nil if synchronizer == nil

      synchronizer.request_recovery!(delay: GameRoomSync::ERROR_BACKOFF) if !synchronizer.recovery_pending?
      return :unavailable
    end
    return nil if payload[0] == nil

    room, game_snapshot, activity_entries = payload
    game = game_snapshot == nil ? game_definition(room.table["game"]) : game_definition(game_snapshot.session["game"])
    replay = if game == nil || game_snapshot == nil
      nil
    else
      game.replay(game_snapshot.session, game_snapshot.events, @games)
    end
    if replay != nil
      statistics_observer_for(game, service: statistics_service, viewer: statistics_viewer,
        ranking_login: observation_current)&.call(game_snapshot.session, replay)
    end
    players = game_snapshot == nil ? [] : @games.players_for(game_snapshot.session)
    GameRoomLifecycle::State.new(
      room: room,
      game_snapshot: game_snapshot,
      game: game,
      replay: replay,
      players: players,
      activity_entries: activity_entries
    )
  end

  def run_game_screen(session, game = nil, table:, prepared_screen: nil)
    self.class.cancel_new_table_notice(table)
    game ||= game_definition(session["game"])
    problem = if game
      game.validation_error(game.options_from_json(session["options"]), recorded: true)
    else
      _("This game is not supported by this version of Power Games.")
    end
    if problem
      action = GameRoomUI.choose_index(problem, [_("Try again"), _("Leave table")], program: self)
      return action == 0 ? :retry : :back
    end

    if prepared_screen
      prepared_screen.attach_table_layout(@table_layouts&.[](@lobby.table_id(table)))
      return prepared_screen.run
    end
    build_game_screen(session, game, table: table, layout: @table_layouts&.[](@lobby.table_id(table))).run
  ensure
    prepared_screen&.close_covered_session
  end

  def build_game_screen(session, game, table:, layout:)
    synchronizer = GameRoomSync::Controller.new(
      transport: @transport,
      table_id: @lobby.table_id(table),
      session_id: @games.session_id(session),
      reconnect: -> { activate_table_transport(table) }
    )
    synchronizer.update_session(@games.session_id(session), discard_pending: true)
    GameScreen.new(
      program: self,
      game_services: game_local_services,
      question_reports: @question_reports,
      repository: @games,
      game: game,
      session: session,
      table: table,
      table_owner: @lobby.owner_of(table),
      room_snapshot_provider: -> { @lobby.snapshot_for(table) },
      synchronizer: synchronizer,
      invite_online: ->(current_table) { show_invite_users(current_table, source: :online) },
      invite_contacts: ->(current_table) { show_invite_users(current_table, source: :contacts) },
      membership_tracker: room_membership_tracker(table),
      game_status_changed: ->(current_table, active) { @lobby.set_game_active(current_table, active) },
      statistics_observer: statistics_observer_for(game),
      completion_observer: tournament_completion_observer(table),
      activity_repository: @table_activity,
      game_name: ->(id) { game_name(id) },
      send_chat: ->(current_table, message, _users, **options) do
        @table_activity.append(table: current_table, kind: "chat", message: message, **options)
      end,
      layout: layout,
      manage_computer: ->(current_table, action, participant) { change_room_computer(current_table, action, participant) },
      manage_observer: ->(current_table, action, participant = nil) { change_observer_mode(current_table, action, participant) },
      manage_teams: ->(current_table) { change_table_teams(current_table) },
      save_table_history: ->(entries, players) { save_table_history(entries,game:game,players:players.map { |person| GameRoomParticipants.display_name(person) }) },
      save_recording: ->(client) { save_audio_history(client) },
      edit_options: ->(current_table) { change_table_game_options(current_table) },
      abort_game: ->(current_table, current_session) { abort_current_game(current_table, current_session) },
      leave_table: ->(current_table,&after_transfer) { leave_table_from_screen(current_table,&after_transfer) },
      save_game: game.supports_saved_games? && !GameRoomTournamentMarker.present?(table, session) ?
        method(:save_current_game) : nil
    )
  end

  def change_table_game_options(table)
    state = load_room_state(table, title: _("Updating table"), force: true)
    return false unless editable_table_state?(state)
    previous = state.room.table["game_options"].to_s
    options = configure_game_options(state.game, initial_options: state.game.options_from_json(previous), submit_label: _("Save changes"))
    return false if options == nil
    if (preparation = state.game.build_table_preparation(self))
      options = preparation.prepare(options)
      return false if options == nil
    end
    options = state.game.table_options_after_edit(state.game.options_from_json(previous), options)
    # Editing an unrelated option must not throw away the accepted line-up.
    participants = state.room.game_participants
    assignment = state.game.prepared_team_assignment(state.game.options_from_json(previous), players: participants)
    if assignment && state.game.team_size(options, player_count: participants.length) == assignment.team_size
      options = state.game.with_team_assignment(options, players: participants, seats: assignment.seats_for(participants))
    else
      options = options.reject { |key, _| [GameRoomTeams::OPTION_KEY, GameRoomTeams::PLAYERS_KEY].include?(key) }
    end
    current = load_room_state(table, title: _("Updating table"), force: true)
    unless editable_table_state?(current) && current.session_id(@games) == state.session_id(@games) &&
        current.room.table["game_options"].to_s == previous && same_participant_order?(state.room.participants, current.room.participants) &&
        same_participant_order?(state.room.game_participants, current.room.game_participants)
      alert(_("The table changed while you were editing. Open its settings again."))
      return false
    end
    count = current.room.game_participants.length
    # A waiting room need not yet have enough people to start. Once populated,
    # keep the game's participant-dependent restrictions (e.g. domino set size).
    count = nil if count < current.game.minimum_players_for_options(options)
    error = current.game.validation_error(options, player_count: count)
    error ||= table_setup_error(current.game, options, current.room)
    if error != nil
      alert(error)
      return false
    end
    result = run_network_task(_("Saving table settings")) do
      @transport.change_game_options(table: current.room.table, options: JSON.generate(options),
        expected_options: previous, expected_session_id: current.session_id(@games))
    end
    alert(_("The table changed while you were editing. Open its settings again.")) if result == false
    if result == true
      remember_multiple_choice_options(current.game, current.game.effective_option_definitions(options), options)
    end
    result == true
  end

  def table_setup_error(game, options, room)
    if game.private_table_required?(options) && room.table["private"] != true
      return _("Daily Krowa requires a private table. Create a new private table for this variant.")
    end
    owner = @lobby.owner_of(room.table)
    if !game.role_selection_allowed?(options) && room.observer?(owner)
      return _("You are observing. Choose to play the next game before switching to this variant.")
    end
    room.members.each do |member|
      error = game.table_join_error(options, viewer: member, owner: owner)
      return error if error
    end
    capacity = game.session_history_capacity(options)
    if capacity && @transport.game_action_limits(room.table)["max_stack_entries"].to_i < capacity
      return _("This table cannot hold the full history of a game with these settings. Create a new table with these settings.")
    end
    nil
  end

  def editable_table_state?(state)
    state.is_a?(GameRoomLifecycle::State) && state.available? && !state.active? && state.game != nil &&
      !GameRoomTournamentMarker.present?(state.room.table, state.session) &&
      !legacy_table?(state.room.table) &&
      GameRoomParticipants.same?(Session.name, @lobby.owner_of(state.room.table)) &&
      !(state.session == nil && !state.room.table["resume_save_id"].to_s.empty?) &&
      !(state.session.to_h["__frozen"] && !state.session.to_h["__aborted"])
  end

  def abort_current_game(table, session)
    return false if legacy_table?(table)
    return false unless confirm(_("End the current game for everyone? The table and chat will stay open, and no winner will be recorded."))
    state = load_room_state(table, title: _("Updating table"), force: true)
    return false unless state.is_a?(GameRoomLifecycle::State) &&
      GameRoomParticipants.same?(Session.name, @lobby.owner_of(state.room.table)) &&
      state.session_id(@games) == @games.session_id(session)
    return true if state.session.to_h["__aborted"]
    return false unless state.active? && !state.session.to_h["__frozen"]
    run_network_task(_("Ending game")) { @transport.abort_game(state.session) } == true
  end

  def legacy_table?(row)
    row.key?("__discovery_protocol") && row["__discovery_protocol"].to_i < GameRoomLiveSessionStore::CURRENT_DISCOVERY_PROTOCOL
  end

  def play_game_sound(name)
    GameRoomSounds.play(self, name)
  end

  def play_game_sounds(names)
    GameRoomSounds.play_all(self, names)
  end

  def game_room_sound_enabled?(name)
    GameRoomPreferences.sound_enabled?(game_room_settings, name)
  end

  def game_room_optional_sounds?
    game_room_settings["optional_game_sounds"] != false
  end

  def toggle_optional_game_sounds
    values = EltenAPI::Tasks.run(title: _("Saving sound settings"), ui: :none, cancellable: false) do
      self.class.volume_settings(self).update do |settings|
        settings["optional_game_sounds"] = settings["optional_game_sounds"] == false
      end
    end
    speak(values["optional_game_sounds"] ? _("Additional game sound effects enabled.") : _("Additional game sound effects disabled."))
    true
  rescue IOError, SystemCallError => error
    Log.warning("Power Games sound effects setting: #{error.class}: #{error.message}") if defined?(Log)
    speak(_("The sound setting could not be saved."))
    false
  end

  def game_room_sound_volume(name)
    GameRoomPreferences.sound_volume(game_room_settings, name)
  end

  def deathmatch_hrtf?
    game_room_settings['deathmatch_hrtf'] != false
  end

  def save_deathmatch_hrtf(enabled)
    update_game_room_settings do |state|
      state['deathmatch_hrtf'] = enabled == true
      state
    end
    @game_room_settings = game_room_settings.merge('deathmatch_hrtf' => enabled == true)
  rescue StandardError => error
    Log.warning("ELTEN Game Room could not save the 3D sound setting: #{error.class}: #{error.message}") if defined?(Log)
  end

  def game_room_music_gain
    values = game_room_settings
    GameRoomPreferences.music_enabled?(values) ? values.fetch('sound_volumes').fetch('music') / 100.0 : 0.0
  end

  def toggle_game_room_audio(music:, staged_toggle: nil)
    if staged_toggle
      enabled = staged_toggle.call(music)
    else
      settings = game_room_settings
      previous_master = GameRoomPreferences.master_sound_level(settings)
      enabled = music ? !GameRoomPreferences.music_enabled?(settings) : settings["sounds_muted"] == true
      key = music ? "music_enabled" : "sounds_muted"
      return unless self.class.volume_settings(self).set_switch(key, music ? enabled : !enabled)

      refresh_game_room_mixer(previous_master)
    end
    if music
      speak(enabled ? _("Power Games music enabled.") : _("Power Games music disabled."))
    else
      speak(enabled ? _("Power Games sounds enabled.") : _("Power Games sounds muted."))
    end
  rescue StandardError => error
    Log.warning("ELTEN Game Room mixer switch failed: #{error.class}: #{error.message}") if defined?(Log)
    speak(_("The sound setting could not be saved."))
  end

  def refresh_game_room_mixer(previous_master)
    master = GameRoomPreferences.master_sound_level(game_room_settings)
    GameRoomSoundOutput.current(self)&.master_changed(previous_master, master) if master != previous_master
    background_music.update
  end

  def game_room_hrtf?(game_id)
    GameRoomPreferences.hrtf_game?(game_room_settings, game_id)
  end

  def adjust_game_room_volume(key, group: nil, reader: nil, writer: nil, announce: true)
    groups = GameRoomPreferences::SOUND_GROUPS
    step = group ? 1 : 10
    @game_room_volume_group ||= 0
    levels = reader == nil ? GameRoomPreferences.sound_volumes(game_room_settings) : reader.call
    if key < 0
      @game_room_volume_group = (@game_room_volume_group + (key == -2 ? -1 : 1)) % groups.length
    else
      group ||= groups.fetch(@game_room_volume_group)
      previous = levels.fetch(group)
      level = (previous + (key == 2 ? -step : step)).clamp(0, 100)
      if level != previous
        if writer != nil
          writer.call(group, level)
        else
          previous_master = GameRoomPreferences.master_sound_level(game_room_settings)
          return unless self.class.volume_settings(self).set(group, level)
          refresh_game_room_mixer(previous_master)
        end
        levels[group] = level
      end
    end
    group ||= groups.fetch(@game_room_volume_group)
    level = levels.fetch(group)
    announce_game_room_volume(group, level) if announce
    level
  rescue StandardError => error
    Log.warning("ELTEN Game Room volume update failed: #{error.class}: #{error.message}") if defined?(Log)
    speak(_("The sound volume could not be saved."))
    nil
  end

  def announce_game_room_volume(group, level)
    speak(_("%{group}, %{volume}%%") % { group: _(GameRoomUI::VOLUME_LABELS.fetch(group)), volume: level })
  end

  def announce_volume_save_error
    writer = self.class.instance_variable_get(:@volume_settings)
    speak(_("The sound volume could not be saved.")) if writer&.take_error
  end

  def room_membership_tracker(row)
    @room_membership_trackers ||= {}
    @room_membership_trackers[@lobby.table_id(row)] ||= GameRoomSounds::MembershipTracker.new
  end

  def table_voice_context(row)
    local=@table_layouts.to_h[row['__id']]&.voice_button&.voice_table || row
    table_voice_membership&.context(local) || local
  end

  def forget_room_membership(row, disconnect_voice: true)
    local=table_voice_context(row)
    departed = if (membership=table_voice_membership)
      membership.depart(local, disconnect: disconnect_voice)
    else
      true
    end
    if !departed
      alert(_("Could not disconnect the voice conversation. Open Conferences to leave it."))
    end
    @room_membership_trackers&.delete(@lobby.table_id(row))
  end

  def valid_player_count?(game, count)
    return false if game == nil

    minimum = [game.minimum_players.to_i, 1].max
    maximum = [game.maximum_players.to_i, minimum].max
    count.to_i.between?(minimum, maximum)
  end

  def invalid_player_count_message(game, current_count)
    return _("This game is not supported by this version of Power Games.") if game == nil

    minimum = [game.minimum_players.to_i, 1].max
    maximum = [game.maximum_players.to_i, minimum].max
    count = current_count.to_i
    requirement = if minimum == maximum
      _("This game requires exactly %{required} players.") % { required: minimum }
    else
      _("This game requires from %{minimum} to %{maximum} players.") % { minimum: minimum, maximum: maximum }
    end
    attendance = n_(
      "There is currently %{current} player at the table.",
      "There are currently %{current} players at the table.",
      count
    ) % { current: count }
    "#{requirement} #{attendance}"
  end

  def game_definition(game_id)
    GAME_REGISTRY.build(game_id)
  end

  def game_name(game_id)
    GAME_REGISTRY.name(game_id) || game_id.to_s
  end

  def default_table_name
    _("%{user}'s table") % { user: Session.name.to_s }
  end
end

EltenGameRoom.remember_settings(game_room_boot_settings) if game_room_boot_settings
GameRoomInvitationReceipts.install(EltenGameRoom)

require_relative 'lib/deathmatch/test_match_program'
EltenGameRoom.prepend(GameRoomDeathmatch::TestMatchProgram)

# Optional test-only tools are absent from ordinary staged packages. Use the
# native loader so this also works with virtual, binary-loaded source files.
game_room_boot_runtime.require_file('developer/entry') if game_room_boot_runtime&.respond_to?(:require_file)
