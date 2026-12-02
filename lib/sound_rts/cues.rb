# frozen_string_literal: true

module GameRoomRTS
  # Stable SoundRTS effect IDs; choose variants on the presentation side only.
  # A viewer who turns audio off must not change the simulation's RNG stream.
  module Cues
    MOD_IDS = [1000, 1016, 1027, 1034, 1035, 1036, 1037, 1038, 1039, 1040, 1041,
      1042, 1043, 1046, 1047, 1048, 1049, 1050, 1052, 1053, 1054, 1055, 1056,
      1057, 1058, 1059, 1060, 1061, 1062, 1063, 1064, 1065, 1067, 1068, 1069,
      1070, 1078, 1091, 1092, 1093, 1097, 1098, 1099, 1300, 1307, 1308, 1324].freeze
    COUNT_KEYS=[6000,6100].map do |base|
      (0..10).map { |n| :"#{base==6100 ? 'own' : 'other'}_progress_#{n}" }.freeze
    end.freeze
    COUNT_RECORDINGS=COUNT_KEYS.each_with_index.flat_map { |keys,i| keys.each_with_index.map { |key,n| [key,6000+i*100+n] } }.to_h.freeze
    # The other side sometimes hears the non-verbal death sound instead of
    # the actor. Never apply a language offset to that recording.
    FIELD_ACTORS=[1100,1200,1309,1310].freeze
    SPOKEN_IDS=([1194,1195,1196]+FIELD_ACTORS+COUNT_RECORDINGS.values).freeze
    EVENTS = {
      own_loss:[1310],other_loss:[1309,1051],own_complete:[1200],other_complete:[1100],
      wind: [1000], fire: [1016], fire_low:[1016], blocked: [1027], order_denied: [1029], harvest_wood: [1034, 1035, 1036, 1037],
      mine: [1038], melee: [1039, 1040, 1041], arrow: [1042], arrow_hit: [1043],
      build: [1046, 1048, 1049], collapse: [1047], farm: [1050], mill: [1052],
      walk: [1053, 1054], forest: [1055, 1056, 1057, 1058], meadow: [1059, 1060, 1061, 1062, 1063],
      town: [1064], river: [1065], walk_wood: [1067, 1350], walk_forest: [1069, 1070],
      walk_mud:[1087,1349],walk_water:[1088,1348],walk_snow:[1346,1347],
      tool_hit:[1008],miss:[1012],steel_hit:[1302],shaft_hit:[1301],
      siege_idle:[1311,1312,1313], undead_attack:[1031], corpse:[1332,1333,1334],
      zombie:[1335], own_zombie:[1336], skeleton:[1337],
      attack_alert: [1078], passage: [1091], bridge: [1092], healed: [1097],
      store_wood: [1098], store_gold: [1099], forge: [1300], keep: [1307], castle: [1308],
      defeat: [1324],
      # These actions/sources have no equivalent in the mod. Do not import the
      # base directory wholesale or substitute stock versions of modded cues.
      target: [1003], building_alert: [1079], siege_move: [1082, 1083], siege_launch: [1084], siege_hit: [1085],
      sail: [1088], hoof: [1303, 1304], dragon: [1314], dragon_death: [1316],
      fly: [1317, 1318], cast: [1322], magic_hit: [1323], production: [1327],
      teleport: [1328], embark: [1330], disembark: [1331],
      holy: [1339], meteors: [1341], lake: [1342], marsh: [1343], walk_gravel: [1344, 1345],
      ford_water: [1090], stable_yard: [1305,1306], mage_tower: [1319], dragon_lair: [1320],
      workshop: [1321], watchtower: [6112], scout_watch: [6111], cannon_watch: [6113], ocean: [1089]
    }.merge(COUNT_RECORDINGS.transform_values { |id| [id] }).transform_values(&:freeze).freeze
    # 1068 and 1093 are shipped by the mod; the pinned style does not assign them
    # to a gameplay event. Retain it in the bank; don't invent a combat signal.
    BASE_IDS = (EVENTS.values.flatten.uniq - MOD_IDS - SPOKEN_IDS).sort.freeze
    # These are spoken actor clips, not battlefield effects. Polish upstream
    # has no recorded actor, so its spoken acknowledgement uses Polish TTS.
    ACTOR_OFFSETS={'en'=>0,'cs'=>10000,'es'=>20000,'ru'=>30000}.freeze
    ACTORS=ACTOR_OFFSETS.transform_values { |offset| (1194..1196).map { |n| n+offset }.freeze }.freeze
    ACTOR_SOURCE=ACTOR_OFFSETS.flat_map do |lang,offset|
      SPOKEN_IDS.map { |n| [n+offset,[lang,n].freeze] }
    end.to_h.freeze
    ALL_IDS = (MOD_IDS + BASE_IDS + ACTOR_SOURCE.keys).sort.freeze
    BANKS=ACTOR_OFFSETS.to_h do |lang,offset|
      counts=(0..10).flat_map { |n| [6100+offset+n,6000+offset+n] }
      [lang,([1327,*counts.first(2),1003,1091,1092,1027,1029,*ACTORS[lang],*counts]+FIELD_ACTORS.map { |id| id+offset }+MOD_IDS+BASE_IDS).uniq.freeze]
    end.freeze
    NAMES=ALL_IDS.to_h { |id| [id,"soundrts_#{id}".freeze] }.freeze
    FRAME_LIMIT = 48
    MOVEMENT=%i[walk walk_wood walk_forest walk_mud walk_water walk_snow walk_gravel hoof siege_move sail fly].freeze
    # Style-defined ambient noises are separate from actions (e.g. crossing a bridge).
    BUILDING_VOICES={hall: :town,keep: :keep,castle: :castle,farm: :farm,mill: :mill,forge: :forge,
      stables: :stable_yard,tower: :mage_tower,lair: :dragon_lair,workshop: :workshop,guard: :watchtower,
      watchpost: :scout_watch,cannon_tower: :cannon_watch,great_hall: :town,pig_farm: :farm}.freeze
    TERRAIN_VOICES={plain: :meadow,meadow: :meadow,forest: :forest,dense_forest: :forest,mountain: :wind,pass: :wind,bridge: :river,
      river: :river,ford: :ford_water,marsh: :marsh,sea: :lake,lake: :lake,ocean: :ocean}.freeze
    LOOPS=%i[wind river ford_water marsh lake ocean fire fire_low].freeze
    MOBILE_VOICES={rider: :stable_yard,catapult: :siege_idle,battleship: :siege_idle,dragon: :dragon,
      zombie: :zombie,skeleton: :skeleton}.freeze
    AMBIENT=(BUILDING_VOICES.values+TERRAIN_VOICES.values+MOBILE_VOICES.values+[:fire,:fire_low,:own_zombie,:corpse]).uniq.freeze
    AMBIENT_LIMIT=8
    PRIORITY = {building_alert:9, attack_alert:9, collapse:8, defeat:8, teleport:7, meteors:7,
      embark:7, disembark:7, production:6, build:6, own_complete:6, other_complete:5, own_loss:5,other_loss:4, healed:5, holy:5, cast:5, dragon:5,
      siege_launch:4, melee:4, arrow:4, mine:2, harvest_wood:2, store_wood:2, store_gold:2}.merge(COUNT_RECORDINGS.transform_values { 6 }).freeze

    def self.name(id)
      NAMES[id]
    end

    # At most one datagram per seat. Keep important events at the source:
    # once an alarm is evicted here, the sound mixer cannot prioritize it.
    class Frame
      def initialize
        @lanes=Array.new(10) { {} }
        @size=0
        @moving=0
      end
      def add(pair,tick)
        expire(tick)
        return unless audible?(pair)
        rank=PRIORITY.fetch(pair[1],1)
        lane=@lanes[rank]
        if lane.key?(pair)
          return if lane[pair]==tick
          lane.delete(pair) # keep oldest first inside each rank
        else
          if @size==FRAME_LIMIT
            victim=eviction(pair,rank)
            return unless victim
            old_lane,old_pair=victim
            old_lane.delete(old_pair)
            @moving-=1 if MOVEMENT.include?(old_pair[1])
            @size-=1
          end
          @size+=1
          @moving+=1 if MOVEMENT.include?(pair[1])
        end
        lane[pair]=tick
      end
      def listen(sector,width)
        return if @listener==sector && @width==width
        @listener,@width=sector,width
        @lanes.each do |lane|
          lane.delete_if do |pair,_|
            next false if audible?(pair)
            @size-=1
            @moving-=1 if MOVEMENT.include?(pair[1])
            true
          end
        end
      end
      def drain(tick)
        expire(tick)
        return [] if @size.zero?
        out=[]
        @lanes.reverse_each do |lane|
          lane.each_key { |pair| out << pair if yield(pair[0],pair[1]) }
          lane.clear
        end
        @size=0
        @moving=0
        out
      end
      private
      # Protect one nearby movement source from routine work and combat,
      # while a frame full of critical alarms still keeps those alarms.
      def eviction(incoming,rank)
        moving=MOVEMENT.include?(incoming[1])
        protected=nil
        @lanes.each_with_index do |lane,old_rank|
          lane.each_key do |pair|
            if @moving==1 && MOVEMENT.include?(pair[1]) && !moving
              protected=[lane,pair]
              next
            end
            return [lane,pair] if old_rank<=rank || moving && @moving.zero? && old_rank<8
          end
        end
        protected if rank>=8
      end
      def audible?(pair)
        return true unless @listener
        return true if PRIORITY.fetch(pair[1],1)>=8
        (pair[0]%@width-@listener%@width).abs<=1 && (pair[0]/@width-@listener/@width).abs<=1
      end
      def expire(tick)
        return if @tick==tick
        @tick=tick
        return if @size.zero?
        @lanes.each do |lane|
          while (first=lane.first) && tick-first[1]>3
            lane.shift
            @size-=1
            @moving-=1 if MOVEMENT.include?(first[0][1])
          end
        end
      end
    end
  end
end
