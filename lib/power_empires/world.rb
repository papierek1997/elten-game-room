# frozen_string_literal: true
require_relative 'terrain'
require_relative 'production'
require_relative 'production_progress'
require_relative 'development'
require_relative 'tech_tree'
require_relative 'scenario_events'
require_relative 'neutral_claims'
require_relative 'survival'
require_relative 'magic'
require_relative 'magic_protection'
require_relative 'tower_assembly'
require_relative 'dragon_growth'
require_relative 'dragon_sight'
require_relative 'air_sight'
require_relative 'submarines'
require_relative 'order_rules'
require_relative 'time_pressure'
require_relative 'combat'
require_relative 'siege'
require_relative 'movement'
require_relative 'transport_orders'
require_relative 'boarding'
require_relative 'transport_delivery'
require_relative 'transport_shuttle'
require_relative 'field_mechanics'
require_relative 'order_queue'
require_relative 'construction'
require_relative 'repair_priorities'
require_relative 'cues'
require_relative 'fleet'
require_relative 'fleet_combat'
require_relative 'deck_positions'
require_relative 'deck_magic'
require_relative 'fleet_retreat'
require_relative 'fleet_projection'
require_relative 'world_progression'
require_relative 'fortification_combat'
require_relative 'building_upgrade_pause'
require_relative 'coast'
require_relative 'sector_reports'
require_relative 'observation_audio'
require_relative 'abandonment'
require_relative 'search_orders'

module GameRoomPowerEmpires
  # A single authoritative, integer-timed world. Orders below take a trusted
  # seat number supplied by the transport, never an owner in the player input.
  class World
    include ProductionProgress
    include OrderQueue
    include Construction
    include RepairPriorities
    include MapEvents
    include NeutralClaims
    include Survival
    include Magic
    include MagicProtection
    include Combat
    include TowerAssembly
    include DragonGrowth
    include DragonSight
    include AirSight
    include Submarines
    include OrderRules
    include TimePressure
    include Siege
    include Movement
    include Boarding
    include TransportOrders
    include TransportDelivery
    include TransportShuttle
    include FieldMechanics
    include Fleet
    include FleetCombat
    include DeckPositions
    include DeckMagic
    include FleetRetreat
    include WorldProgression
    include FortificationCombat
    include BuildingUpgradePause
    include Coast
    include SectorReports
    include ObservationAudio
    include Abandonment
    include SearchOrders
    # Life, weapon strength and period come from the same authored tree as
    # buildings and technology. Movement is expressed in logical map steps.
    TROOPS=%i[worker infantry archer rider catapult air_transport gunship dragon mage priest necromancer boat
      destroyer battleship submarine dark_archer zombie skeleton stone_golem peon grunt].to_h do |k|
      tree=TechTree.rule_for(k); speed=tree.property(k,'speed',1).to_f
      med=case tree.property(k,'airground_type'); when 'air' then :air; when 'water' then :water; else :land end
      [k,[tree.property(k,'hp_max').to_f,tree.property(k,'damage',0).to_f,tree.property(k,'range',0).to_f,
        [(tree.property(k,'cooldown',0).to_f*4).round,1].max,[(6/speed).round,1].max,med].freeze]
    end.freeze
    # cost in gold and wood, time, hit points, completed housing contribution
    BUILDINGS=%i[hall farm barracks mill forge stables workshop lair tower temple crypt shipyard keep castle
      guard watchpost cannon_tower rune_circle earthwork wall gate massive_wall massive_gate great_hall pig_farm orc_barracks].to_h do |k|
      tree=TechTree.rule_for(k)
      cost,ticks=TechTree.price_and_time(k)
      [k,[cost[0].to_i,cost[1].to_i,ticks,tree.property(k,'hp_max').to_f,tree.property(k,'food_provided',0).to_i].freeze]
    end.freeze
    Entity = Struct.new(:id, :seat, :kind, :sector, :hp, :unfinished, :order, :work, :cargo, :ready, :attack_at,
      :aboard, :spell_at, :embarked_at, :engaged_until, :waypoints, :plot, :on_meadow, :mana, :mana_tick,
      :auto_gather, :auto_repair, :stance, :work_node, :previous_sector, :walk_tick, :stride_remainder, :step_at, :engaged_id, :unit_number, :packing_until) do
      # Keep the original kind and public number across landing, conversion
      # and takeoff. The effective medium belongs to this individual.
      attr_accessor :wings_folded, :dragon_stage, :hatched_at, :growth_waiting, :incoming_until
      attr_accessor :depth_state
      attr_writer :legacy_submarine_places
      def places
        return @legacy_submarine_places if @legacy_submarine_places
        kind==:dragon ? DragonGrowth::STAGES.fetch(dragon_stage).places : Training::UNITS.fetch(kind)[2]
      end
      def medium
        wings_folded ? :land : World::TROOPS[kind]&.last
      end
    end
    MAX_WAYPOINTS=8
    # The UI and the referee use the same capacities and cargo volumes.
    TRANSPORT=(TROOPS.keys+BUILDINGS.keys).filter_map do |kind|
      n=TechTree.for.property(kind,'transport_capacity',0).to_i
      [kind,n] if n.positive?
    end.to_h.freeze
    VOLUME=TROOPS.keys.to_h { |k| [k,TechTree.for.property(k,'transport_volume',1).to_i] }.freeze
    WORKERS=%i[worker peon].freeze
    attr_reader :map, :tick, :outcome, :seats
    attr_reader :tree, :opening_ticks
    def opening_truce?; @tick<@opening_ticks; end
    def legacy_march!
      raise ArgumentError, 'march rules already in use' unless @tick.zero?
      @legacy_march=true
    end
    def legacy_opening!
      raise ArgumentError, 'opening already in use' unless @tick.zero?
      @opening_ticks=0
    end

    def initialize(map:, starts:, deposits:, gold: 20, wood: 18, workers: 3, teams: nil, garrisons: nil, objective: nil,
      board:nil,sides:nil,public_seats:nil,seed:0,opening_ticks:0)
      unless starts.length.between?(board ? 1 : 2,board ? 64 : 8) && (board || starts.uniq == starts) &&
          starts.all? { |s| board ? map.sector?(s) : map.occupiable?(s, :land) }
        raise ArgumentError, 'invalid starting sectors'
      end
      raise ArgumentError unless workers.is_a?(Integer) && workers.between?(1, 32)
      @map, @seats, @tick, @identity = map, starts.length, 0, 0
      @assemblies,@assembly_sources,@mounted={},{},{}
      @opening_ticks=opening_ticks
      @public_seats=public_seats || @seats
      @withdrawn={}
      @scores=Array.new(@seats){ Array.new(8,0) } # trained, built, killed, lost, buildings lost, gold, wood, stone
      @board=board
      @tree=board&.materials==3 ? TechTree.for_layer('quarry') : TechTree.for(board&.id)
      @maintenance={}
      prepare_fleet(seed)
      prepare_weapons
      prepare_movement
      @forbidden=Array.new(@seats) { {} }
      @surviving=Array.new(@seats,0)
      @scenario_ai,@factions={},{}
      armies = garrisons || Array.new(@seats) { {worker: workers} }
      unless sides || armies.is_a?(Array) && armies.size == @seats && armies.each_with_index.all? { |roster, i|
        roster.is_a?(Hash) && roster.all? { |k,n| TROOPS.key?(k) && n.is_a?(Integer) && n.between?(1,256) &&
          map.occupiable?(starts[i],TROOPS[k][5]) } && roster.values.sum <= 256 }
        raise ArgumentError, 'invalid scenario garrison'
      end
      public_teams=teams || (0...@public_seats).to_a
      raise ArgumentError unless public_teams.size==@public_seats && public_teams.all? { |t| t.is_a?(Integer) && t.between?(0,15) } &&
        (@public_seats==1 || public_teams.uniq.size>=2)
      @teams = (public_teams+Array.new(@seats-@public_seats,16)).freeze
      @friends=(0...@seats).group_by { |n| @teams[n] }
      @intelligence=@friends.keys.to_h { |team| [team,{}] }
      @passage_memory=@friends.keys.to_h { |team| [team,{}] }
      @computer,@guards,@guarding={},{},{}
      @shot_random=Random.new(seed ^ starts.each_with_index.sum { |v,i| (i+1)*(v+1) })
      @materials=board&.materials || 2
      @extract=%i[goldmine wood quarry].first(@materials).map { |k| [(@tree.property(k,'extraction_time',3).to_f*4).round,@tree.property(k,'extraction_qty',1).to_i] }
      @stock = deposits.to_h do |s, values|
        unless map.sector?(s) && values.is_a?(Array) && values.size == @materials && values.all? { |n| n.is_a?(Integer) && n >= 0 }
          raise ArgumentError, 'invalid deposit'
        end
        [s, values.dup]
      end
      initialize_unit_state(objective)
      @sites = Array.new(map.width * map.height) { {} }
      @free_plots = map.plots.map(&:dup)
      @woods=Array.new(@sites.size,0)
      @economies = armies.map.with_index do |troops,i|
        stock=sides && sides[i][0]
        occupied=if sides
          sides[i][1].sum { |_,type,n| (Training::UNITS[TechTree.kind(type)]&.[](2) || 0)*(n || 0) }
        else
          troops.sum { |kind,n| Training::UNITS.fetch(kind)[2]*n }
        end
        p=Production.new(gold:stock ? stock.fetch(0,0) : gold,wood:stock ? stock.fetch(1,0) : wood,
          stone:stock ? stock.fetch(2,0) : 0,limit:board&.limit,capacity:0,occupied:occupied)
        p.availability { |building,kind| trainable?(i,building,kind) }
        observe_producer(p,i)
        p
      end
      @last_seq = Array.new(@seats, 0)
      prepare_notices
      @outcome, @objective = nil, objective
      if board
        @resource_nodes=board.objects.map { |rows| rows.filter_map { |m,q,p| [m,q,p] if m.is_a?(Integer) } }
        @resource_nodes.each_with_index { |nodes,s| @woods[s]=nodes.count { |i,_,_| i==1 } }
        @scripts=ScenarioEvents.new(board,sides,@public_seats)
        sides.each_with_index { |side,i| place_start(i,side[1]) }
        prepare_entry_claims(board,seed) if board.respond_to?(:entry_claims) && !board.entry_claims.empty?
        @known.each_with_index { |ts,n| ts.keys.each { |k| share_tech(n,k) } }
      else
        starts.each_with_index do |s, seat|
          create(seat, :hall, s)
          armies[seat].each { |kind, n| n.times { create(seat, kind, s) } }
        end
      end
    end
    # Neutral armies are not table seats: they receive neither control nor
    # private network replies, and cannot be credited with a player's win.
    def seats; @public_seats; end

    # Metres per second at the movement speed of the slowest group member.
    def sector_pace(seat,sector,kinds)
      kinds.map { |kind| terrain_stride(kind,sector,seat) }.min*map.sector_width/25.0
    end

    def visible?(seat, sector)
      valid_seat?(seat) && map.sector?(sector) && (@vision[@teams[seat]][sector].positive? || @dragon_views[@teams[seat]].key?(sector))
    end

    # A bounded, seat-private acoustic neighbourhood. Inspect neither armies nor
    # explored-but-unseen squares. Adjoining river tiles make one river, not a choir.
    def ambient_sources(seat, at, point=nil,omniscient:false)
      return [] unless valid_seat?(seat) && @map.sector?(at)
      ear_x,ear_y=point ? Terrain.offset(point) : [0.0,0.375]
      w=@map.width
      x,y=at%w,at/w
      buildings=[]
      nature=[]
      terrain={}
      (-1..1).each do |dy|
        yy=y+dy
        next unless yy.between?(0,@map.height-1)
        (-1..1).each do |dx|
          xx=x+dx
          next unless xx.between?(0,w-1)
          s=yy*w+xx
          next unless omniscient || visible?(seat,s)
          d=(dx-ear_x)**2+(dy-ear_y)**2
          @sites[s].each_value do |source|
            next if source.unfinished || !omniscient && !perceived?(seat,source)
            cue=Cues::BUILDING_VOICES[source.kind] || Cues::MOBILE_VOICES[source.kind]
            cue=nil if source.kind==:rune_circle && !@active_runes&.dig(s,source.id)
            cue=:own_zombie if cue==:zombie && source.seat==seat
            if source.kind!=:rune_circle && (stats=BUILDINGS[source.kind]) && source.hp*3<stats[3]*2
              cue=source.hp*3<stats[3] ? :fire : :fire_low
            end
            next unless cue
            lx,ly=Terrain.offset(source.plot)
            buildings << [(dx+lx-ear_x)**2+(dy+ly-ear_y)**2,s,cue,source.plot]
          end
          # A field full of fallen soldiers is one quiet sound source, not a
          # new voice per casualty. Do not inspect bodies outside current sight.
          if (body=@corpses[s]&.last) && body[2]>@tick && (omniscient || point_in_sight?(@teams[seat],s,body[3]))
            lx,ly=Terrain.offset(body[3])
            nature<<[(dx+lx-ear_x)**2+(dy+ly-ear_y)**2,s,:corpse,body[3]]
          end
          if @resource_nodes
            visible_nodes(seat,s,omniscient).each do |kind,_,p|
              next unless kind==1
              lx,ly=Terrain.offset(p)
              nature<<[(dx+lx-ear_x)**2+(dy+ly-ear_y)**2,s,:forest,p]
            end
            visible_plots(seat,s,omniscient).each do |p|
              lx,ly=Terrain.offset(p)
              nature<<[(dx+lx-ear_x)**2+(dy+ly-ear_y)**2,s,:meadow,p]
            end
          end
          cue=Cues::TERRAIN_VOICES[@map.types[s]]
          next if @resource_nodes && %i[meadow forest].include?(cue)
          prev=terrain[cue]
          terrain[cue]=[d,s,cue,Terrain::CENTER] if cue && (!prev || d<prev[0])
        end
      end
      # Reserve space for water and the closest terrain object even in town;
      # rank remaining voices by distance. Keep one source per real location.
      fixed=terrain.values.sort.first(2)+nature.min(1)
      rest=(buildings+nature).min(Cues::AMBIENT_LIMIT)
      (fixed+rest).uniq.first(Cues::AMBIENT_LIMIT).map { |_,s,cue,point| [s,Cues::AMBIENT.index(cue),point] }
    end

    def summary(seat)
      return unless valid_seat?(seat)
      e = @economies[seat]
      stats={ gold: e.gold, wood: e.wood, housing: e.capacity, in_use: e.occupied, reserved: e.reserved,
        tick: @tick, outcome: @outcome, sequence: @last_seq[seat] }
      stats[:score]=@scores[seat].dup if @outcome
      stats[:stone]=e.stone if @materials==3
      stats[:housing_limit]=e.limit if e.limit
      stats[:eliminated]=true if @eliminated[seat]
      stats[:no_recovery]=true if @survival && @survival[seat]==:no_recovery
      stats
    end
    def participant_fates
      (0...@public_seats).map { |s| @withdrawn[s] ? :surrender : (@eliminated[s] ? :eliminated : nil) }
    end
    def observation_allies(seat)
      return [] unless valid_seat?(seat) && @eliminated[seat]
      (0...@public_seats).select { |s| s!=seat && allied?(seat,s) && !@eliminated[s] }
    end
    # Every rival player is out and the map still demands a neutral army.
    # All of it is public: the fates are announced, the goal is the map's.
    def neutral_stage?(seat)
      return false unless @scripts && seat<@public_seats
      (0...@public_seats).all? { |s| allied?(seat,s) || @eliminated[s] } && @scripts.neutral_objective?(self,@teams[seat])
    end
    def victory_surrenders; Array(@victory_surrenders).dup; end

    # A computer can concede an economically dead position, not a losing
    # battle. A human, an ally, a pending recruit, an armed building or a
    # scripted reinforcement must never be taken out by this heuristic.
    def stranded?(seat,ignore_sites:false)
      return false unless valid_seat?(seat) && seat<@public_seats && @public_seats>1 && @scripts&.elimination_only? &&
        @teams.first(@public_seats).count(@teams[seat])==1 && !@owned[seat].empty?
      e=@economies[seat]
      @owned[seat].each_value.none? do |u|
        next !ignore_sites if u.unfinished
        next true if TROOPS.key?(u.kind) || @weapons[u.kind] || @mounted.key?(u.id) || @upgrades.key?(u.id)
        f=e.status(u.id)
        f && (f[:training] || @tree.list(u.kind,'can_train').any? do |k|
          cost=Training::UNITS[k]
          cost && can_plan_train?(seat,k) && e.gold>=cost[0] && e.wood>=cost[1] && e.stone>=cost[4].to_i &&
            e.capacity-e.occupied>=cost[2]
        end)
      end
    end

    def owned(seat)
      return [] unless valid_seat?(seat)
      @owned[seat].values.map { |e| [e.id, e.kind, e.sector] }
    end

    def roster_version(seat)
      @roster_versions[seat] if valid_seat?(seat)
    end
    def owned_point(seat,id)
      u=@owned[seat][id] if valid_seat?(seat)
      u.plot if u && !u.aboard
    end
    def unit_mana(seat,id)
      u=@owned[seat][id] if valid_seat?(seat)
      [available_mana(u),@tree.property(u.kind,'mana_max',0).to_i] if u && u.mana
    end
    def unit_number(seat,id); @owned[seat][id]&.unit_number if valid_seat?(seat); end
    def distance_to_goal(seat,id); @remaining_path[id] if valid_seat?(seat) && @owned[seat].key?(id); end
    def saved_groups(seat); @named_groups[seat].transform_values(&:keys) if valid_seat?(seat); end

    # Only the owning player may query orders, readiness, wounds or a paid
    # job. Each row is a copy, not a reference into the authority.
    def roster(seat)
      return [] unless valid_seat?(seat)
      @owned[seat].each_value.map { |e| roster_row(e) }
    end

    # Monotonic IDs, with a fixed high-water mark for this sweep. Deaths
    # and new recruits cannot shift a later page or restart a large roster.
    def roster_window(seat,after,ceiling)
      return unless valid_seat?(seat) && [after,ceiling].all? { |v| v.is_a?(Integer) && v>=0 }
      ids=@roster_indexes[seat] ||= @owned[seat].keys.sort
      ceiling=ids.last || 0 if ceiling==0 && after==0
      return if after>ceiling
      start=ids.bsearch_index { |id| id>after } || ids.size
      kept=ids.slice(start,9).take_while { |id| id<=ceiling }
      page=kept.first(8)
      result={ 'ceiling'=>ceiling,'done'=>kept.size<=8,'rows'=>page.map { |id| roster_row(@owned[seat].fetch(id)) },
        'points'=>page.map { |id| owned_point(seat,id) },'modes'=>page.map { |id| automation_flags(seat,id) } }
      result['mana']=page.map { |id| unit_mana(seat,id) }
      result['numbers']=page.map { |id| @owned[seat].fetch(id).unit_number }
      result['dist']=page.map { |id| @remaining_path[id] } if page.any? { |id| @remaining_path.key?(id) }
      if @group_revision[seat].positive?
        result['groups']=[@group_revision[seat],page.map { |id| @unit_slot[id] || 0 }.join,@last_seq[seat]]
      end
      # The group menu must not switch the single detailed factory query
      # back and forth between buildings. Include just its decision fields.
      jobs=page.filter_map do |id|
        f=factory(seat,id)
        [id,f[:repeat],f[:training],f[:queued],f[:cancel_research],f[:research],f[:paused_research],f[:resuming],f[:paused_upgrade],f[:upgrade_resuming]] if f
      end
      result['jobs']=jobs unless jobs.empty?
      result['fleet']=page.filter_map { |id| state=fleet_status(seat,id); FleetProjection.encode(id,state) if state }
      result
    end

    def allied?(a, b)
      valid_seat?(a) && valid_seat?(b) && @teams[a] == @teams[b]
    end
    def team_for(seat); @teams[seat] if valid_seat?(seat); end

    def defeated?(seat)
      valid_seat?(seat) && @outcome.is_a?(Integer) && @teams[seat]!=@outcome
    end

    def visible_sectors(seat)
      return [] unless valid_seat?(seat)
      team=@teams[seat]
      full=@vision.fetch(team).keys
      views=@dragon_views.fetch(team)
      views.empty? ? full : full|views.keys
    end

    # One lookup on explicit input; no full map broadcast or per-tick search.
    # A mine last seen beyond the fog stays on the chart until seen again.
    def find_sector(seat,from,kind,step)
      return unless valid_seat?(seat) && map.sector?(from) && [-1,1].include?(step) &&
        %w[scouted resources enemy unexplored].include?(kind)
      team=@teams[seat]
      squares=case kind
        when 'scouted' then visible_sectors(seat)
        when 'unexplored' then @charting[seat] ? [] : @sites.each_index.reject { |s| @explored[team].key?(s) }
        when 'resources' then @charting[seat] ? @stock.keys : @charted_deposits[team].keys
        when 'enemy' then visible_sectors(seat).select { |s| @sites[s].each_value.any? { |u| !allied?(seat,u.seat) && perceived?(seat,u) } }
        end
      return if squares.empty?
      anchor=@owned[seat].each_value.first
      here=anchor ? anchor.sector : from
      ox,oy=(anchor&.plot || Terrain::CENTER).divmod(101)
      ax=(here%map.width)*100+ox; ay=(here/map.width)*100+oy
      squares<<from unless squares.include?(from)
      squares.sort_by! { |s| [((s%map.width)*100+50-ax)**2+((s/map.width)*100+50-ay)**2,s] }
      squares[(squares.index(from)+step)%squares.size]
    end

    def owned_barrier_exits(seat)
      return {} unless valid_seat?(seat)
      (@barriers || {}).each_with_object({}) { |(edge,u),h| h[u.id]=edge.dup if u.seat==seat }
    end

    def technologies(seat)
      return unless valid_seat?(seat)
      allowed=->(k) { @tree.allows?(seat,k,@standing,@known,@forbidden) }
      {known: @known[seat].keys, forbidden:@forbidden[seat].keys, researching: @labs[seat].to_h { |id,(tech,due)| [id,[tech,@economies[seat].status(id)&.[](:paused_remaining) || due-@tick]] },
        # @labs contains progress for one project per building. Reservations
        # include every paid project, even those waiting behind a recruit.
        ordered_research:@researching[seat].keys,
        available:Development::TECH.keys.select { |k| allowed.call(k) && !@researching[seat].key?(k) },
        spells:Development::MAGIC.keys.select { |k| spell_available?(seat,k) },
        upgrades:%i[hall keep watchpost archer earthwork wall gate].to_h { |k| [k,@tree.list(k,'can_upgrade_to').select(&allowed)] }}
    end
    def spell_available?(seat,k)
      caster,tech=Development::MAGIC.fetch(k)
      a=Development::ABILITY[k]
      (!tech || @known[seat][tech]) && (!a || @tree.list(caster,'can_use').include?(a) && !@forbidden[seat][a])
    end

    def can_plan_build?(seat,kind,s)
      BUILDINGS.key?(kind) && !build_choices(seat,s,[kind]).empty?
    end

    def build_choices(seat,s,candidates=BUILDINGS.each_key)
      return [] unless valid_seat?(seat) && visible?(seat,s) && map.occupiable?(s,:land)
      coast=map.adjacent(s).any? { |p| map.occupiable?(p,:water) }
      builders=WORKERS.select { |kind| @number_pools[seat].key?(kind) }
      candidates.select { |kind| builders.any? { |k| @tree.list(k,'can_build').include?(kind) } &&
        build_site?(s,kind) && (kind!=:rune_circle || rune_builder_present?(seat,s)) && (kind!=:shipyard || coast) && @tree.allows?(seat,kind,@standing,@known,@forbidden) }
    end
    def upgrade_choices(seat,id)
      u=@owned[seat][id]
      return [] unless u && !u.unfinished && !u.order && !@upgrades.key?(id) && !@paused_upgrades.key?(id) && !@labs[seat].key?(id)
      f=@economies[seat].status(id)
      return [] if f && (f[:training] || f[:repeat] || f[:queued].positive?)
      @tree.list(u.kind,'can_upgrade_to').select { |k| @tree.allows?(seat,k,@standing,@known,@forbidden) }
    end

    # The roster rounds health up. Consult the owner's exact condition
    # and budget using the same fractional charges as repair_unit.
    def repair_condition(seat,id)
      return unless valid_seat?(seat)
      site=@owned[seat][id]
      return unless damaged_building?(site)
      site.hp.fdiv(maximum_health(site))
    end
    def repairs_funded?(seat,ids,reserve,steps)
      return false unless valid_seat?(seat)
      budget=[reserve[0]*1000,reserve[1]*1000,0]
      ids.tally.each do |id,crew|
        site=@owned[seat][id]
        return false unless damaged_building?(site)
        cost,gain=maintenance(site.kind)
        work=steps*crew
        work=[work,((maximum_health(site)-site.hp)/gain).ceil].min if gain.positive?
        cost.each_with_index { |c,i| budget[i]+=c*work }
      end
      @economies[seat].affords_parts?(budget)
    end
    def can_plan_train?(seat,kind)
      valid_seat?(seat) && Training::UNITS.key?(kind) && @tree.allows?(seat,kind,@standing,@known,@forbidden)
    end
    def trainable?(seat,producer,kind); @tree.list(producer,'can_train').include?(kind) && can_plan_train?(seat,kind); end

    def last_spell(seat,spell)
      @cast_at[seat][spell] if valid_seat?(seat)
    end

    def landed?(seat,kind,sector)
      @landings && valid_seat?(seat) && @landings[seat].key?([kind,sector])
    end

    def factory(seat, id)
      return unless valid_seat?(seat) && @owned[seat].key?(id)
      status=@economies[seat].status(id)
      if (job=@paused_upgrades[id])
        status=(status || {building:@owned[seat][id].kind,queued:0}).merge(
          paused_upgrade:job.first,upgrade_remaining:job.last,upgrade_resuming:!!@resume_upgrades[id])
      end
      status
    end

    # Knowing a sector from an earlier visit does not provide live enemy
    # counts, an enemy's build order or refreshed remaining resources.
    def survey(seat, s, positions:false,omniscient:false)
      return unless valid_seat?(seat) && map.sector?(s)
      team = @teams[seat]
      return { visibility: :unknown } unless omniscient || @charting[seat] || @explored[team].key?(s)
      base = { terrain: @map.types[s], visibility: :remembered,wrap_exits:map.wrapped_exits(s).dup,
        wrap_only_exits:map.wrap_only_exits(s).dup }
      base[:water_edges]=map.adjacent(s).select do |other|
        next unless omniscient || @charting[seat] || @explored[team].key?(other)
        next unless map.occupiable?(s,:water) || map.occupiable?(other,:water)
        # Inspect a cliff from the ship and back. This is a cursor edge only.
        map.height_at(other)==map.height_at(s) || (!@legacy_coastal_rules &&
          (@destroyer_sonar&.dig(team,s).to_i.positive? || @destroyer_sonar&.dig(team,other).to_i.positive?))
      end
      base[:high]=true if map.height_at(s).positive?
      unless omniscient || visible?(seat,s)
        coast=shores(seat,s)
        base[:shores]=coast unless coast.empty?
        exits=@passage_memory[team][s]&.map(&:dup)
        fresh=[]
        exits&.each do |row|
          next unless visible?(seat,row[0])
          row[2]=map.passable?(s,row[0],team)
          fresh<<row[0]
        end
        return base.merge(last_contacts:last_contacts(team,s),exits:exits,fresh_exits:fresh,
          ground:map.occupiable?(s,:land),water:map.occupiable?(s,:water),air:map.occupiable?(s,:air))
      end
      counts = Hash.new(0)
      points={} if positions
      @sites[s].each_value do |e|
        next unless omniscient || perceived?(seat,e)
        key=[e.seat,e.kind]
        counts[key]+=1
        points[key] ||= e.plot if positions
      end
      base[:points]=points if positions
      base.merge(visibility: :visible, partial:!omniscient && !!partial_sight?(seat,s), counts: counts, deposits: visible_stock(seat,s,omniscient),
        shores:shores(seat,s,omniscient:omniscient),
        ground:map.occupiable?(s,:land),water:map.occupiable?(s,:water),air:map.occupiable?(s,:air),high:map.height_at(s).positive?,plots:visible_plots(seat,s,omniscient).size,
        wall_exits:free_exits(s),
        exits:map.exits(s).map { |dest| [dest,map.crossing(s,dest),map.passable?(s,dest,team)] })
    end

    def terrain_marks(seat,s,omniscient:false)
      return [] unless omniscient || visible?(seat,s)
      deposits=Array.new(@materials)
      visible_nodes(seat,s,omniscient)&.each { |kind,_,point| deposits[kind] ||= point }
      deposits+[visible_plots(seat,s,omniscient).first]
    end
    def target_point(seat,s,id,omniscient:false)
      return unless omniscient || visible?(seat,s)
      case id.first
      when :own then owned_point(seat,id[1]) if @owned[seat][id[1]]&.sector==s
      when :deposit then terrain_marks(seat,s,omniscient:omniscient)[id[1]]
      when :plots then visible_plots(seat,s,omniscient).first
      when :entity then @sites[s][id[1]]&.then { |u| u.plot if omniscient || perceived?(seat,u) }
      when :node,:plot then id.last if omniscient || !partial_sight?(seat,s) || point_in_sight?(@teams[seat],s,id.last)
      when :army then @sites[s].each_value.find { |u| u.seat==id[1] && u.kind==id[2] && (omniscient || perceived?(seat,u)) }&.plot
      end
    end

    def take_events(seat)
      return [] unless valid_seat?(seat)
      events = @events[seat]
      @events[seat] = []
      @notice_groups[seat].clear
      events
    end

    # These were recorded for a seat which owned the target or saw the event.
    OWN_CUES=%i[own_loss attack_alert collapse dragon_death].freeze
    private_constant :OWN_CUES

    # Audio is ephemeral, subject to the same fog as sector contents, and
    # NEVER a server history entry. A covered game does not replay old hits.
    def take_activity(seat)
      return [] unless valid_seat?(seat)
      @sound_frames[seat].drain(@tick) { |where,cue| OWN_CUES.include?(cue) || visible?(seat,where) }
    end

    # Presentation interest only: never changes visibility or simulation RNG.
    def audio_listener(seat,sector)
      return unless valid_seat?(seat) && map.sector?(sector)
      @sound_frames[seat].listen(sector,map.width)
    end

    # Sequence is consumed once even on a rule rejection, not on a gap.
    # Replayed/retained input can never pay for a building or a unit twice.
    def command(seat, seq, action, ids, target = nil)
      return :seat unless valid_seat?(seat)
      return :sequence unless seq.is_a?(Integer) && seq.positive?
      return :duplicate if seq <= @last_seq[seat]
      return :gap unless seq == @last_seq[seat] + 1
      @last_seq[seat] = seq
      @order_details[seat]={}
      if action==:formation
        return :finished if @outcome || @withdrawn[seat]
        return form_group(seat,ids,target)
      end
      return default_at(seat,ids,target) if action==:contextual
      op=action==:modified && target.is_a?(Array) ? target.first : action
      if ids.is_a?(Array) && ids.size>1 && INDIVIDUAL_ORDERS.include?(op)
        return :selection unless ids.size<=256 && ids.uniq.size==ids.size &&
          ids.all? { |id| (u=@owned[seat][id]) && !u.aboard }
        # Use one journal operation. Each participant revalidates *its own*
        # jobs and costs. A busy or unaffordable unit cannot veto the others.
        return collect_boarding_warnings { command_individually(seat,action,ids,target) } if op==:embark
        return command_individually(seat,action,ids,target)
      end
      command_group(seat,action,ids,target)
    end
    INDIVIDUAL_ORDERS=%i[upgrade pause_upgrade resume_upgrade cancel_job train train_once stop_training cancel_training research pause_research resume_research refit cancel_refit deck_cast rally cast load load_all unload unload_here deliver embark fold_wings spread_wings].freeze
    private def command_individually(seat,action,ids,target)
      first_error=nil
      unfunded=[0,0] if action==:upgrade
      accepted=false
      ids.each do |id|
        result=command_group(seat,action,[id],target)
        if unfunded && result==:resources
          price=TechTree.upgrade_cost(@owned[seat].fetch(id).kind,target)
          2.times { |i| unfunded[i]+=price[i] }
        end
        if result==:ok then accepted=true
        else first_error||=result end
      end
      if accepted && unfunded && unfunded.any?(&:positive?)
        bank=@economies[seat]
        missing=[[unfunded[0]-bank.gold,0].max,[unfunded[1]-bank.wood,0].max]
        @order_details[seat].each_value { |d| d[4]=missing if d[0]==:upgrade }
      end
      accepted ? :ok : first_error
    end
    private def command_group(seat,action,ids,target)
      if action==:modified
        units=ids.is_a?(Array) ? ids.map { |id| @owned[seat][id] } : []
        result=release_retasked_crew(action,units) { dispatch_modified(seat,ids,target) }
        remember_confirmed_order(seat,target[0],target[1],ids) if result==:ok
        return result
      end
      units=ids.is_a?(Array) ? ids.map { |id| @owned[seat][id] } : []
      result=release_retasked_crew(action,units) { apply_order(seat,action,ids,target) }
      remember_confirmed_order(seat,action,target,ids) if result==:ok
      if result==:ok && action!=:waypoint
        ids.each { |id| clear_order_queue(id); @imperative_orders.delete(id) } unless %i[train_once auto_gather auto_repair repeat_search mode_defensive mode_offensive surface submerge].include?(action) ||
          !@legacy_order_rules && %i[rally deck_mode deck_assign pause_research resume_research].include?(action)
      end
      result
    end

    def order_confirmation(seat)
      valid_seat?(seat) ? @order_details[seat].values : []
    end
    private def remember_confirmed_order(seat,action,target,ids)
      return if ids.empty?
      actor=@owned[seat][ids.first]
      key=[action,target,actor && BUILDINGS.key?(actor.kind)]
      detail=(@order_details[seat][key]||=[action,target,[]])
      detail[2]<<ids.first if action==:upgrade || detail[2].empty?
    end

    def apply_order(seat,action,ids,target)
      return :finished if @outcome || @withdrawn[seat]
      return resign(seat,ids,target) if action==:resign
      return :selection unless ids.is_a?(Array) && ids.size.between?(1, 256) && ids.uniq.size == ids.size
      list = ids.map { |id| @owned[seat][id] }
      return :selection unless list.all? && list.none?(&:aboard)
      if action==:cancel_job
        return :invalid unless list.one? && [nil,:construction,:upgrade,:research].include?(target)
        if target
          u=list.first
          actual=u.unfinished ? :construction : (@upgrades.key?(u.id) || @paused_upgrades.key?(u.id) ? :upgrade : :research)
          return :unavailable if actual!=target
        end
        return cancel_job(seat,list.first)
      end
      return :selection if list.any?(&:unfinished)
      return upgrade_pause_order(action,list,target) if %i[pause_upgrade resume_upgrade].include?(action)
      return :upgrading if list.any? { |u| @upgrades.key?(u.id) }
      e = @economies[seat]
      return fleet_action(seat,action,list,target) if %i[pause_research resume_research refit cancel_refit deck_mode deck_assign deck_cast].include?(action)
      case action
      when :attach_tower then return start_assembly(seat,list,target)
      when :cancel_attachment
        return :invalid unless list.one? && !target && @assemblies.key?(list.first.id)
        stop_assembly(list.first.id)
        return :ok
      when :siege then return begin_siege(seat,list,target)
      when :search then return search_order(seat,list,target)
      when :repeat_search then return repeat_search_order(list,target)
      when :fold_wings,:spread_wings then return wing_order(list,action,target)
      when :surface,:submerge then return submarine_order(list,action,target)
      when :train, :train_once, :stop_training, :cancel_training, :rally, :build, :upgrade, :research
        return issue_production_order(seat, action, list, target, e)
      when :waypoint, :position, :mode_defensive, :mode_offensive, :block, :hold, :focus_fire, :move, :scout, :advance, :patrol, :gather
        return issue_movement_order(seat, action, list, target)
      when :tend, :auto_gather, :auto_repair, :work, :resume_build, :repair_all, :repair
        return issue_worker_order(seat, action, list, target)
      when :embark
        return embark_order(seat,list,target)
      when :pickup
        # Internal half of Enter (never accepted as a remote command). A
        # passenger already on board or subsequently retasked is not an error.
        rider=@owned[seat][target]
        return :ok unless rider && rider.order==[:embark,list.first.id] && !rider.aboard
        return carry_order(list.first,:load,rider.id)
      when :load,:load_all,:unload,:unload_here,:deliver,:shuttle
        return :transport unless list.one?
        if target.nil? && %i[load_all unload].include?(action) && BUILDINGS.key?(list.first.kind)
          target=list.first.sector
        end
        return issue_transport_order(list.first,action,target)
      when :cast
        if list.one? && target.is_a?(Array) && target.size==1 && Development::SELF_SPELLS.include?(target[0])
          return cast(list.first,target[0],list.first.sector)
        end
        return :spell unless list.size==1 && target.is_a?(Array) && target.length.between?(2,4)
        return cast(list.first,*target)
      when :stop
        return :selection unless list.all? { |unit| TROOPS.key?(unit.kind) }
        list.each { |unit| set_order(unit, nil) }
      else
        return :unavailable
      end
      :ok
    end

    private :apply_order

    def step
      return if @outcome
      remember_sector_presence
      @tick += 1
      advance_submarines unless @depth_changes.empty?
      @march_pace.clear unless @march_pace.empty?
      @finished_progress.clear unless @finished_progress.empty?
      advance_progress unless @progress_times.empty?
      if @withdrawal_pending
        @withdrawal_pending=false
        teams=(0...@public_seats).filter_map { |seat| @teams[seat] unless @owned[seat].empty? || @withdrawn[seat] }.uniq
        if teams.size<=1 && !(@scripts && !@legacy_surrender && @scripts.neutral_objective?(self,teams.first))
          @outcome=teams.first || :draw
          @victory_surrenders=@pending_surrenders
          update_eliminations
          return
        end
        @pending_surrenders=[]
      end
      advance_dragons
      advance_magic
      advance_strategy
      advance_fires; advance_panics; advance_refits; advance_decks
      update_map_effects
      @scenario_ai.each_value(&:update)
      advance_completed_upgrades
      advance_assemblies unless @assemblies.empty?
      advance_producers
      advance_resumed_upgrades unless @resume_upgrades.empty?
      # No entity additions/removals while the active orders are iterated.
      @local_jobs&.clear
      @repair_sites&.clear
      @targets_here&.clear
      @idle_jobs&.clear
      clear_resource_routes
      @arriving_casters=[]
      @arriving_builders={}
      @entities.each_value do |u|
        if @tick<u.ready
          if (node=u.work_node)
            square,kind,plot=node
            remaining=u.ready-@tick
            elapsed=@extract[kind][0]-remaining
            period=kind==1 ? 6 : 7
            activity(square,kind==1 ? :harvest_wood : :mine,plot || u.plot,source:u) if elapsed.positive? && (elapsed%period).zero?
          end
          next
        end
        nearby_workers_job(u) if WORKERS.include?(u.kind) && (@tick+u.id)%4==0
        do_work(u) if u.order && !@panic.key?(u.id) && !@refits.key?(u.id)
      end
      place_arriving_construction
      # A successful spell can add or convert units. Never mutate the main
      # entity collection from inside its work iteration.
      @arriving_casters.each do |u|
        next unless @entities[u.id] && u.order&.first==:cast
        res=cast(u,*u.order.drop(1),travelling:true)
        next if res==:approaching || u.order&.first==:converting
        set_order(u,nil); notice(u.seat,:queue_failed,u.sector,u.kind) unless res==:ok
      end
      advance_order_queues unless @order_queues.empty?
      resolve_crossings unless @advances.empty?
      resolve_entry_claims if @claim_arrivals || @claim_presence&.any?
      combat
      resolve_entry_claims if @claim_presence&.any?
      report_secured_sectors
      broadcast_local_activity
      living = @owned.each_index.select { |seat| !@owned[seat].empty? && !@abandoned_teams&.key?(@teams[seat]) }.map { |s| @teams[s] }.uniq
      if @scripts
        check_survival
        @outcome ||= @scripts.advance(self)
      elsif @objective
        @outcome = @objective.call(self,living)
      elsif living.length < 2
        @outcome = living.empty? ? :draw : living.first
      end
      check_time_pressure
      update_eliminations
    end

    private

    # Let every seat that can see or hear it record this tick's local activity.
    def broadcast_local_activity
      @local_activity.each do |(square,_cue,hidden_owner,_zone,hidden_kind),pair|
        observation_effect(nil,pair)
        @public_seats.times do |seat|
          next unless visible?(seat,square)
          hidden=hidden_owner && !allied?(hidden_owner,seat) && hidden_kind
          next unless point_in_sight?(@teams[seat],square,pair[2],hidden)
          record_sound(seat,pair)
        end
      end
      @local_activity.clear
    end

    def initialize_unit_state(objective)
      @entities = {}
      @order_queues={}
      @construction_plans={}
      @automatic_repairs,@repair_crews,@repair_rescues={},{},{}
      @imperative_orders={}
      @owned = Array.new(@seats) { {} }
      @eliminated = Array.new(@seats,false)
      @charting = Array.new(@seats,false)
      @number_pools=Array.new(@seats) { {} }
      @roster_versions = Array.new(@seats,0)
      @roster_indexes = Array.new(@seats)
      @depots = Array.new(@seats) { {} }
      @standing = Array.new(@seats) { Hash.new(0) }
      @known = Array.new(@seats) { {} }
      @labs = Array.new(@seats) { {} }
      @progress_jobs,@progress_times,@finished_progress={},{},{}
      @upgrades={}
      @order_details=Array.new(@seats) { {} }
      @paused_upgrades,@resume_upgrades={},{}
      @researching = Array.new(@seats) { {} }
      @cast_at = Array.new(@seats) { {} }
      @corpses,@summons,@spell_fields,@healers={},{},[],{}
      @regenerating={}; @regeneration=TROOPS.keys.to_h { |k| [k,@tree.property(k,'hp_regen',0).to_f] }
      @field_damage={storm: :meteors,blight: :deadly_fog,exorcism: :exorcism_field}.to_h { |spell,k| [spell,@tree.property(k,'harm_level',1).to_i/7.5] }
      @landings = Array.new(@seats) { {} } if objective
      @passengers = {}
      @vision = @teams.uniq.to_h { |t| [t, Hash.new(0)] }
      @origins = @teams.uniq.to_h { |t| [t, Hash.new(0)] }
      @detection=@teams.uniq.to_h { |t| [t,Hash.new(0)] }
      @destroyer_sonar={}
      @air_scouts=@teams.uniq.to_h { |t| [t,{}] }
      @air_footprints={}
      prepare_dragon_sight
      @explored = @teams.uniq.to_h { |t| [t, {}] }
      @charted_deposits = @teams.uniq.to_h { |t| [t, {}] }
    end

    def issue_production_order(seat, action, list, target, e)
      case action
      when :train, :train_once, :stop_training, :cancel_training, :rally
        return :selection unless list.size == 1 && Training::BUILDINGS.key?(list.first.kind) && e.status(list.first.id)
        id = list[0].id
        accepted = case action
        when :train, :train_once
          return :prerequisite unless trainable?(seat,list[0].kind,target)
          return e.order_once(id,target) if action==:train_once
          e.order(id, target)
        when :stop_training then e.stop(id)
        when :cancel_training then e.cancel(id)
        when :rally then (map.sector?(target) || resource_target?(seat,target)) && e.rally(id,target)
        end
        return accepted ? :ok : :unavailable
      when :build
        return :workers unless list.all? { |u| WORKERS.include?(u.kind) }
        return :building unless target.is_a?(Array) && target.size.between?(2,3) && BUILDINGS.key?(target[0])
        kind, square, exit_to = target
        return :prerequisite unless list.map(&:kind).uniq.all? { |k| @tree.list(k,'can_build').include?(kind) } &&
          @tree.allows?(seat,kind,@standing,@known,@forbidden)
        return :sector unless map.sector?(square) && visible?(seat, square) && map.next_step(list[0].sector, square, :land,@teams[seat])
        return :rune_keeper if kind==:rune_circle && !rune_builder_present?(seat,square)
        return :shore if kind == :shipyard && !map.adjacent(square).any? { |s| map.occupiable?(s, :water) }
        return :site unless build_site?(square,kind)
        return :site if target.size==3 && !(exit_structure?(kind) ? free_exits(square).include?(exit_to) : @free_plots[square].include?(exit_to))
        return :route unless list.all? { |u| map.next_step(u.sector,square,:land,@teams[seat]) }
        g, w = BUILDINGS.fetch(kind)
        return :resources unless e.spend(g, w)
        begin_construction(seat,list,kind,square,exit_to)
      when :upgrade
        return :selection unless list.size==1
        u=list.first
        return :prerequisite unless upgrade_choices(seat,u.id).include?(target)
        source=BUILDINGS[u.kind] || Training::UNITS.fetch(u.kind)
        dest=BUILDINGS[target] || Training::UNITS.fetch(target)
        return :resources unless e.spend(*TechTree.upgrade_cost(u.kind,target))
        time=BUILDINGS.key?(target) ? (dest[2]-source[2]) : (dest[3]-source[3])
        @upgrades[u.id]=[target,@tick+[time,1].max]
        e.hold_upgrade(u.id,true)
        start_progress(u.id,:upgrade,@tick,[time,1].max)
        set_order(u,nil)
      when :research
        job = Development::TECH[target]
        lab = list.first
        return :research unless list.size == 1 && job && @tree.list(lab.kind,'can_research').include?(target)
        return :prerequisite unless @tree.allows?(seat,target,@standing,@known,@forbidden)
        return :known if @known[seat][target] || @researching[seat].key?(target)
        accepted=e.research(lab.id,target)
        return accepted unless accepted==:ok
        @researching[seat][target] = lab.id
      end
      :ok
    end

    def issue_movement_order(seat, action, list, target)
      case action
      when :waypoint
        return :sector unless map.sector?(target)
        return :selection unless list.all? { |u| TROOPS.key?(u.kind) && (!u.order || %i[move advance].include?(u.order[0])) }
        changes=list.reject { |u| (u.waypoints&.last || u.order&.[](1) || u.sector)==target }
        return :sector if changes.empty?
        return :route_full if changes.any? { |u| u.waypoints && u.waypoints.size>=MAX_WAYPOINTS }
        return :route unless changes.all? { |u| map.next_step(u.waypoints&.last || u.order&.[](1) || u.sector,target,u.medium,@teams[seat]) }
        changes.each do |u|
          if u.order
            (u.waypoints ||= []) << target
          else
            set_order(u,[:move,target])
          end
        end
      when :position
        return :sector unless target.is_a?(Array) && target.length==2 && map.sector?(target[0]) &&
          target[1].is_a?(Integer) && target[1].between?(0,10200)
        return :route unless list.all? { |u| u.medium && map.next_step(u.sector,target[0],u.medium,@teams[seat]) }
        list.each { |u| set_order(u,[:position,target[0],target[1]]) }
      when :mode_defensive, :mode_offensive
        return :invalid unless target.nil?
        return :selection unless list.all? { |u| TROOPS.key?(u.kind) }
        list.each { |u| u.stance=action==:mode_defensive ? :defensive : :offensive }
      when :block
        return :sector unless target.is_a?(Array) && target.size==2 && target.all? { |s| map.sector?(s) } && map.crossing(*target) && visible?(seat,target[0])
        return :route unless list.all? { |u| u.medium==:land && @weapons.key?(u.kind) && map.next_step(u.sector,target[0],:land,@teams[seat]) }
        list.each { |u| set_order(u,[:block,*target]) }
      when :hold
        return :selection unless list.all? { |u| @weapons.key?(u.kind) && TROOPS.key?(u.kind) }
        list.each { |u| set_order(u,[:hold]) }
      when :focus_fire
        return :no_target unless target.is_a?(Array) && target.length.between?(2,3) && map.sector?(target[0]) &&
          visible?(seat,target[0]) && @sites[target[0]].each_value.any? { |v| v.kind==target[1] && (!target[2] || v.id==target[2]) && !allied?(seat,v.seat) && perceived?(seat,v) }
        return :selection unless list.all? { |u| TROOPS.key?(u.kind) && @weapons.key?(u.kind) }
        if TROOPS[target[1]]&.last==:air && list.any? { |u| !@weapons[u.kind].air }
          return :selection unless @sites[target[0]].each_value.any? { |v|
            v.kind==target[1] && (!target[2] || v.id==target[2]) && v.wings_folded &&
              !allied?(seat,v.seat) && perceived?(seat,v) }
        end
        return :no_target if list.any? { |u| blocked_focus?(u,target[0],target[1]) }
        return :route unless list.all? { |u| attack_destination(u,*target) }
        list.each { |u| set_order(u,[:focus_fire,*target]) }
      when :move, :scout, :advance, :patrol, :gather
        return :sector unless map.sector?(target)
        if action==:patrol
          return :selection unless list.all? { |u| (stats=TROOPS[u.kind]) && stats[1].positive? }
          return :sector if list.all? { |u| u.sector==target }
        end
        if action == :gather
          return :workers unless list.all? { |unit| WORKERS.include?(unit.kind) }
          return :deposit unless visible?(seat, target) && visible_stock(seat,target).any?(&:positive?)
        end
        return :route unless list.all? { |unit|
          unit.medium && map.next_step(unit.sector,target,unit.medium,@teams[seat])
        }
        list.each { |unit| set_order(unit, action==:patrol ? (unit.sector==target ? nil : [action,target,unit.sector]) : [action,target]) }
      end
      :ok
    end

    def issue_worker_order(seat, action, list, target)
      case action
      when :tend
        return :workers unless list.all? { |u| WORKERS.include?(u.kind) }
        return :route unless map.sector?(target) && visible?(seat,target) &&
          list.all? { |u| map.next_step(u.sector,target,:land,@teams[seat]) }
        list.each { |u| set_order(u,[:tend,target]) }
      when :auto_gather, :auto_repair
        return :invalid unless target==true || target==false
        return :workers unless list.all? { |u| WORKERS.include?(u.kind) }
        list.each { |u| action==:auto_gather ? u.auto_gather=target : u.auto_repair=target }
        if action==:auto_repair && !target
          list.each { |u| finish_nearby_repair(u) if @automatic_repairs[u.id]&.[](1)==:nearby }
        end
      when :work
        # Choose gold or wood explicitly when both exist in one sector.
        return :deposit unless resource_target?(seat,target)
        sq, resource = target
        return :workers unless list.all? { |u| WORKERS.include?(u.kind) }
        return :deposit unless visible?(seat, sq) && @stock[sq] && visible_stock(seat,sq)[resource].positive?
        return :route unless list.all? { |u| map.next_step(u.sector, sq, :land,@teams[seat]) }
        list.each { |u| set_order(u, [:gather,*target]) }
      when :resume_build
        site = @entities[target]
        return :building unless site&.unfinished && allied?(seat,site.seat) && list.all? { |u| WORKERS.include?(u.kind) && map.next_step(u.sector, site.sector, :land,@teams[seat]) }
        list.each { |unit| set_order(unit, [:build, site.id]) }
      when :repair_all
        return :invalid unless target.nil?
        return :workers unless list.all? { |u| WORKERS.include?(u.kind) }
        sites=@owned[seat].each_value.select { |v| damaged_building?(v) }
        choices=list.map { |u| [u,@legacy_worker_rules ? repair_target(u,sites) : automatic_repair_target(u,sites,:all)] }
        return :no_repairs if choices.none?(&:last)
        choices.each do |u,site|
          next unless site
          set_order(u,[:repair_all,site.id])
          remember_automatic_repair(u,site,:all) unless @legacy_worker_rules
        end
      when :repair
        site = @entities[target]
        return :building unless site && allied?(seat,site.seat) && wounded?(site)
        return :workers unless list.all? { |u| WORKERS.include?(u.kind) && map.next_step(u.sector,site.sector,:land,@teams[seat]) }
        list.each { |u| set_order(u,[:repair,site.id]) }
      end
      :ok
    end

    def tend_sector(unit, target, doing)
      # An explicit standing order. It never commandeers a worker who was
      # told to do something else. Finish carrying a load before retasking.
      unless unit.cargo
        return travel(unit,target) unless unit.sector==target
        @local_jobs||={}
        jobs=@local_jobs[[unit.seat,target]] ||= begin
          here=@sites[target].each_value.select { |v| allied?(unit.seat,v.seat) }
          repair=here.select { |v| wounded?(v) }
          [here.select(&:unfinished),repair,Array(@stock[target])]
        end
        if (site=jobs[0].find(&:unfinished))
          release_automatic_repair(unit.id)
          next_job=[:build,site.id]
        elsif (site=@legacy_worker_rules ? jobs[1].find { |v| wounded?(v) && @economies[unit.seat].affords_parts?(maintenance(v.kind).first) } : automatic_repair_target(unit,jobs[1],target))
          next_job=[:repair,site.id]
        else
          bank=@economies[unit.seat]
          allowed=jobs[2].each_index.select { |i| jobs[2][i].positive? && store_for(unit,i) }
          counts=[bank.gold,bank.wood,bank.stone]
          material=allowed.min_by { |i| [counts[i],(unit.id+i)%@materials] }
          next_job=[:gather,target,material] if material
        end
      else
        next_job=[:gather,target,unit.cargo[0]]
      end
      if next_job
        do_work(unit,next_job)
        unit.order=doing
      else
        unit.ready=@tick+12
      end
    end

    def report_missing_store(unit,target,material)
      @missing_stores||={}
      key=[unit.seat,target,material]
      notice(unit.seat,:no_store,target,material) unless @missing_stores[key]
      @missing_stores[key]=true
      nil
    end

    def gather_resources(unit, target, material, doing)
      return if @shuttle_of && shuttle_worker(unit)
      if unit.cargo
        # A worker may keep a load when re-tasked. Do not invent resources
        # or unload at a destroyed base.
        material_id=unit.cargo[0]
        base=store_for(unit,material_id)
        # One incident per collection area, even if workers arrive on different ticks.
        if !base
          return report_missing_store(unit,target,material_id)
        end
        @missing_stores.delete([unit.seat,target,material_id]) if @missing_stores && !@missing_stores.empty?
        return travel(unit, base.sector) unless unit.sector == base.sector
        return unless walk_to(unit,base.plot,metres(1))
        kind, amount = unit.cargo
        bonus=@depots[unit.seat].each_value.map { |v| @tree.list(v.kind,'storage_bonus')[kind].to_i }.max || 0
        bonus=0 if unit.cargo[2]==:shuttle # carried from another field
        amount+=bonus
        @scores[unit.seat][5+kind]+=amount
        @economies[unit.seat].deposit(kind.zero? ? amount : 0, kind == 1 ? amount : 0, kind==2 ? amount : 0)
        activity(unit.sector,kind==1 ? :store_wood : :store_gold,base.plot)
        unit.cargo = nil
        unit.ready = @tick + 4
      elsif unit.sector != target
        travel(unit, target)
      else
        stock = @stock[target]
        i = material || (stock && stock.index(&:positive?))
        unless i && stock[i].positive?
          announce_depletion(unit.seat,target,material)
          unit.order = nil
          return
        end
        point=doing[3]
        if @resource_nodes
          node=resource_node_for(unit,target,i,point)
          if !node && point && !@legacy_order_rules
            # The chosen tree or mine ran out. Go on with the nearest one.
            node=resource_node_for(unit,target,i,nil)
            unit.order=[:gather,target,i] if node && unit.order.equal?(doing)
          end
          return set_order(unit,nil) unless node
        end
        return if node && !walk_to(unit,node[2],metres(0.7))
        key=[target,i,node && node[2]]
        if unit.work_node!=key
          activity(unit.sector,i==1 ? :harvest_wood : :mine,node ? node[2] : unit.plot)
          unit.work_node=key
          unit.ready=@tick+@extract[i][0]
          return
        end
        unit.work_node=nil
        amount=[stock[i],@extract[i][1]].min
        if @resource_nodes
          nodes=@resource_nodes[target]
          amount=[amount,node.fetch(1)].min
          if (node[1]-=amount).zero?
            nodes.delete(node)
            @free_plots[target]<<node[2]
            @woods[target]-=1 if i==1
            map.flora(target,@woods[target],@free_plots[target].size)
          end
        end
        stock[i] -= amount
        announce_depletion(unit.seat,target,i) if stock[i].zero?
        if stock[i].zero? && stock.none?(&:positive?)
          @vision.each { |team,sectors| @charted_deposits[team].delete(target) if sectors.key?(target) }
        end
        unit.cargo = [i, amount]
        unit.ready = @tick + 1
      end
    end

    def work_on_building(unit, target)
      plan=@construction_plans[target]
      return approach_construction(unit,plan) if plan
      site = @entities[target]
      unless site&.unfinished && allied?(unit.seat,site.seat)
        unit.order = nil
        return
      end
      return travel(unit, site.sector) unless unit.sector == site.sector
      return unless walk_to(unit,site.plot,metres(1))
      return if site.kind==:rune_circle && !rune_builder_present?(site.seat,site.sector)
      maximum=maximum_health(site)
      ticks=BUILDINGS.fetch(site.kind)[2]
      activity(unit.sector,:build,unit.plot,source:unit) if ((@tick+unit.id)%16).zero?
      before=site_health(maximum,site.work,ticks)
      site.work += 1
      # Preserve damage incurred during construction; completion is not a heal.
      site.hp=(site_health(maximum,site.work,ticks)-(before-site.hp)).round(6)
      if site.work >= ticks
        commission(site)
        @scores[site.seat][1]+=1
        notice(site.seat, :built, site.sector, site.kind,site.plot)
        unit.order = nil
      end
    end

    def continue_repairs(unit, target)
      unless @legacy_worker_rules
        @repair_sites||={}
        sites=@repair_sites[unit.seat] ||= @owned[unit.seat].each_value.select { |v| damaged_building?(v) }
        site=automatic_repair_target(unit,sites,:all)
        return set_order(unit,nil) unless site
        if unit.order!=[:repair_all,site.id]
          previous=unit.order
          unit.order=[:repair_all,site.id]
          @imperative_orders[unit.id]=unit.order if @imperative_orders[unit.id].equal?(previous)
        end
        return repair_unit(unit,site.id)
      end
      site=@owned[unit.seat][target]
      unless damaged_building?(site) && map.next_step(unit.sector,site.sector,:land,@teams[unit.seat])
        @repair_sites||={}
        sites=@repair_sites[unit.seat] ||= @owned[unit.seat].each_value.select { |v| damaged_building?(v) }
        site=repair_target(unit,sites)
        return set_order(unit,nil) unless site
        previous=unit.order
        unit.order=[:repair_all,site.id]
        @imperative_orders[unit.id]=unit.order if @imperative_orders[unit.id].equal?(previous)
      end
      do_work(unit,[:repair,site.id])
    end

    def repair_unit(unit, target)
      site = @entities[target]
      unless site && allied?(unit.seat,site.seat) && wounded?(site)
        unit.order = nil
        return
      end
      unless site.sector == unit.sector
        return @automatic_repairs.key?(unit.id) ? move(unit,site.sector) : travel(unit,site.sector)
      end
      return unless walk_to(unit,site.plot,metres(1))
      cost,gain=maintenance(site.kind)
      # The reference charges and repairs in 300 ms work increments. Keep
      # their rate independent of the port's 250 ms clock and match speed.
      calls,unit.work=(unit.work+250).divmod(300)
      if calls.positive?
        if @economies[unit.seat].spend_parts(cost)
          site.hp=[(site.hp+gain).round(6),maximum_health(site)].min
        else
          # A repair ordered by the player waits for materials.
          finish_nearby_repair(unit) unless unit.order&.first==:repair_all ||
            !@legacy_order_rules && !@automatic_repairs.key?(unit.id)
        end
      end
    end

    # Map losses are authoritative even while other armies keep fighting.
    # Campaigns may have reinforcements: an empty roster alone is not defeat.
    def update_eliminations
      changed=false
      @public_seats.times do |seat|
        gone=@withdrawn[seat] || (@scripts ? @scripts.eliminated?(seat) : !@objective && @owned[seat].empty?)
        next unless gone && !@eliminated[seat]
        @eliminated[seat]=true
        changed=true
        if @public_seats>1 && !@withdrawn[seat]
          reason=:no_recovery if @survival && @survival[seat]==:no_recovery
          notice(seat,:defeat,0,reason)
          @public_seats.times { |viewer| notice(viewer,:eliminated,0,seat) unless viewer==seat }
        end
      end
      return unless changed && @public_seats>1 && (!@scripts || @scripts.elimination_only?)
      alive=(0...@public_seats).filter_map { |seat| @teams[seat] unless @eliminated[seat] }
      @public_seats.times do |seat|
        # A defeated ally retains team vision until the whole team is out.
        # Afterwards the whole map's geography opens, never other armies:
        # an eliminated friend must not relay a survivor's moves by chat.
        @charting[seat]=true if @eliminated[seat] && !alive.include?(@teams[seat])
      end
    end

    def place_start(seat,entries)
      entries.each do |square,word,n,health,exit_to,info|
        if word.start_with?('-')
          @forbidden[seat][TechTree.kind(word[1..])]=true
          next
        end
        kind=TechTree.kind(word)
        case @tree.property(kind,'class')
        when 'building','soldier','worker'
          n.times do
            entity=create(seat,kind,@board.number(square),exit_to:exit_to)
            entity.hp=entity.hp*health/100.0 if health && health<100
            if info.is_a?(Hash) && @board.respond_to?(:entry_claims)
              (@claim_buildings||={})[info['key']]=entity.id if info['key']
              info.fetch('posts',[]).each do |type,count,hp|
                count.times do
                  guard=create(seat,type.to_sym,entity.sector)
                  guard.hp=guard.hp*hp/100.0 if hp<100
                  @economies[seat].receive_unit(guard.places)
                  board_rider(entity,guard,initial:true)
                end
              end
            end
          end
        when 'upgrade' then @known[seat][kind]=true
        when 'effect' then starting_effect(seat,kind,@board.number(square))
        else raise ArgumentError,"unsupported starting asset: #{word}"
        end
      end
      @owned[seat].each_value { |u| equip_new_unit(u) }
    end

    def roster_row(e)
      berth = @entities[e.aboard] if e.aboard
      order=berth ? [:aboard,berth.id] : (@upgrades.key?(e.id) ? upgrade_activity(e) : e.order&.dup)
      if e.packing_until && e.packing_until>@tick && !berth
        order=[:packing_siege]
      elsif order&.first==:siege
        order=order.first(4) << (order[6] ? (order[6]>@tick ? 1 : 2) : 0)
      end
      if order&.first==:build && (plan=@construction_plans[order[1]])
        order.concat([plan[:kind],plan[:sector]])
      end
      order||=@economies[e.seat].active_order(e.id) if BUILDINGS.key?(e.kind)
      order[4]=upgrade_activity(e,paused:true) if order && @paused_upgrades.key?(e.id)
      order||=upgrade_activity(e,paused:true) if @paused_upgrades.key?(e.id)
      order.concat([e.waypoints.size,e.waypoints.last]) if !berth && order && e.waypoints
      [e.id, e.kind, berth ? berth.sector : e.sector, e.hp.ceil, e.unfinished, order]
    end

    def free_exits(s)
      map.exits(s).reject { |to| @barriers&.key?([s,to].minmax) }
    end
    def exit_structure?(kind); @tree.property(kind,'is_buildable_on_exits_only')=='1'; end
    def build_site?(s,kind)
      return !free_exits(s).empty? if exit_structure?(kind)
      @tree.property(kind,'is_buildable_anywhere')=='1' || !@free_plots[s].empty?
    end

    def room_in(ship)
      capacity_of(ship).to_i-(@passengers[ship.id]&.values&.sum || 0)
    end
    def boarding_place(u,ship)
      ship.sector if map.next_step(u.sector,ship.sector,:land,@teams[u.seat])
    end


    def valid_seat?(seat); seat.is_a?(Integer) && seat.between?(0, @seats - 1); end

    def activity(sector, cue, point=Terrain::CENTER,source:nil)
      hidden=source.seat if source && concealed_unit?(source)
      # Merge a dense formation by patch of ground, not by whole map square.
      # Distant sources on opposite sides must retain their own positions.
      zone=point.div(101).div(20)*6+(point%101).div(20)
      @local_activity[[sector,cue,hidden,zone,hidden && source.kind]] ||= [sector,cue,point]
    end

    def record_sound(seat,pair)
      @sound_frames[seat].add(pair,@tick)
      observation_effect(seat,pair)
    end

    def owned_effect(owner,sector,point,mine,theirs,source:nil)
      observation_effect(nil,[sector,theirs,point])
      @public_seats.times do |viewer|
        next unless viewer==owner || (visible?(viewer,sector) &&
          (source ? perceived?(viewer,source) : point_in_sight?(@teams[viewer],sector,point)))
        record_sound(viewer,[sector,viewer==owner ? mine : theirs,point])
      end
    end

    def prepare_notices
      prepare_sector_reports
      @events = Array.new(@seats) { [] }
      @notice_groups=Array.new(@seats) { {} }
      @local_activity = {}
      @army_alerts = Array.new(@seats) { {} }
      @depleted_announced=Array.new(@seats) { {} }
      @advances = {}
      @sound_frames = Array.new(@seats) { Cues::Frame.new }
    end

    def notice(seat, what, where, value,point=Terrain::CENTER,first_attack:false,silent:false)
      q = @events[seat]
      # A frame with 200 identical hits isn't 200 spoken messages.
      key=[@tick,what,where,value]
      groups=@notice_groups[seat]
      last=groups[key]
      if last
        last[4] += 1
        last[5]=true if first_attack
      else
        groups.delete(q.shift.first(4)) if q.size>=128
        q << (groups[key]=[@tick,what,where,value,1])
        q.last << true if first_attack
      end
      cue = case what
      when :embarked then :embark
      when :disembarked then :disembark
      when :built
        owned_effect(seat,where,point,:own_complete,:other_complete) if BUILDINGS.key?(value)
        nil
      when :under_attack then :building_alert
      when :attack,:siege_alert then :attack_alert
      when :offensive then :offensive_signal
      when :lost then BUILDINGS.key?(value) ? :collapse : (value == :dragon ? :dragon_death : nil)
      when :spell then {recall: :teleport,storm: :meteors,blight: :cast,
        exorcism: :holy,vision: :holy,resurrection: :holy,conversion: :cast,summon_dragon: :dragon,raise_dead: :cast}[value]
      end
      if cue && !silent
        if cue==:attack_alert || cue==:offensive_signal
          # Combat signals belong to the commander, not every player
          # with sight of the target. An overview keeps the usual alarm.
          pair=[where,cue,point]
          record_sound(seat,pair) if seat<@public_seats
          observation_effect(nil,pair) if cue==:attack_alert
        elsif [:researched,:trained,:under_attack].include?(what)
          record_sound(seat,[where,cue,point])
        elsif what==:lost
          # The loss may have taken the owner's only sight of this sector.
          record_sound(seat,[where,cue,point]) if seat<@public_seats
          activity(where,cue,point)
        else
          activity(where,cue,point)
        end
      end
    end

    def assign_number(u)
      key=u.unfinished ? :building_site : u.kind
      pool=(@number_pools[u.seat][key] ||= [{},1])
      used,n=pool
      u.unit_number=n
      used[n]=true
      n+=1 while used[n]
      pool[1]=n
    end
    def release_number(u)
      key=u.unfinished ? :building_site : u.kind
      used,n=pool=@number_pools[u.seat].fetch(key)
      used.delete(u.unit_number)
      pool[1]=[u.unit_number,n].min
      @number_pools[u.seat].delete(key) if used.empty?
    end
    def create(seat, kind, s, unfinished:false, exit_to:nil,plot:nil,identity:nil)
      hp = TROOPS[kind]&.first || BUILDINGS.fetch(kind)[3]
      hp=site_health(hp,0,BUILDINGS.fetch(kind)[2]) if unfinished
      u = Entity.new(identity || (@identity += 1), seat, kind, s, hp, unfinished, nil, 0, nil, @tick, @tick)
      u.legacy_submarine_places=1 if kind==:submarine && @legacy_coastal_rules
      max=@tree.property(kind,'mana_max',0).to_i
      u.mana,u.mana_tick=@tree.property(kind,'mana_start',max).to_i,@tick if max.positive?
      @healers[u.id]=u if !unfinished && @tree.property(kind,'heal_level',0).to_i.positive?
      if BUILDINGS.key?(kind)
        anywhere=@tree.property(kind,'is_buildable_anywhere')=='1'
        on_exit=@tree.property(kind,'is_buildable_on_exits_only')=='1'
        u.plot = (plot ? @free_plots[s].delete(plot) : @free_plots[s].shift) unless anywhere || on_exit
        u.on_meadow = !u.plot.nil?
        if on_exit && (to=exit_to || free_exits(s).first)
          (@barriers||={})[[s,to].minmax]=u
          refresh_barrier(u)
          dx,dy=unit_crossing(s,to)
          u.plot=Terrain.point(dx*49,dy*49)
        end
        # The original also allows a starting fort without a meadow. Keep
        # those forts distinct: towers on an overcrowded start are not all
        # allowed to sound from its centre.
        u.plot ||= spare_position(s)
      else
        u.plot=Terrain.point((u.id*23%43)-21,(u.id*31%43)-21)
      end
      register_dragon(u) if kind==:dragon
      @entities[u.id] = @owned[seat][u.id] = @sites[s][u.id] = u
      assign_number(u)
      @regenerating[u.id]=u if @regeneration[kind].to_f.positive?
      @roster_versions[seat] += 1
      @roster_indexes[seat] = nil
      visibility(seat,s,1,kind)
      unit_detector(u,1)
      commission(u) if !unfinished && BUILDINGS.key?(kind)
      equip_new_unit(u)
      u
    end

    def commission(site,keep_production:false)
      bank = @economies[site.seat]
      @tree.classes(site.kind).each { |k| @standing[site.seat][k]+=1 }
      @surviving[site.seat]+=1 if @tree.property(site.kind,'provides_survival','1')!='0'
      @depots[site.seat][site.id] = site unless @tree.list(site.kind,'storable_resource_types').empty?
      bank.change_capacity(BUILDINGS.fetch(site.kind)[4])
      keep_production ? bank.retype(site.id,site.kind) : bank.add(site.id, site.kind, rally: site.sector)
      @healers[site.id]=site if @tree.property(site.kind,'heal_level',0).to_i.positive?
      if site.unfinished
        release_number(site)
        site.unfinished = false
        assign_number(site)
      end
      bank.prerequisites_changed
      refresh_barrier(site)
    end
    # Losing a completed structure removes its housing, prerequisites and
    # paid jobs once, whether it was destroyed, converted or upgraded.
    def decommission(site,keep_production:false)
      @tree.classes(site.kind).each { |k| @standing[site.seat][k]-=1 }
      @surviving[site.seat]-=1 if @tree.property(site.kind,'provides_survival','1')!='0'
      @depots[site.seat].delete(site.id)
      bank=@economies[site.seat]
      bank.destroy(site.id) unless keep_production
      bank.change_capacity(-BUILDINGS.fetch(site.kind)[4])
    end
    def spare_position(s)
      occupied=@sites[s].each_value.filter_map(&:plot)
      return Terrain::CENTER unless occupied.include?(Terrain::CENTER)
      (1..6).each do |r|
        (-r..r).each do |x|
          (-r..r).each do |y|
            next unless x.abs==r || y.abs==r
            p=Terrain.point(x*7,y*7)
            return p unless occupied.include?(p)
          end
        end
      end
      Terrain::CENTER
    end

    def visibility(seat,s,delta,kind,medium=nil)
      @sector_dirty[s]=true
      team = @teams[seat]
      # Troops in the same sector see the same neighbours. Moving an army
      # from one sector to another changes the footprint twice, not N times.
      origins = @origins[team]
      medium||=TROOPS[kind]&.last || :land
      height=kind==:holy_vision || medium==:air ? 2 : map.height_at(s)+@tree.property(kind,'bonus_height',0).to_i
      # Lookouts can see elevated shores. This never changes firing height.
      height=1 if kind==:destroyer && !@legacy_coastal_rules && height.zero?
      footprint=[s,height,medium==:water]
      above_ground=medium==:air && (!@legacy_air_sight || kind==:dragon)
      footprint<<:air if above_ground
      total=origins[footprint]+=delta
      if total.zero?
        origins.delete(footprint)
      elsif total != 1 || delta < 0
        return
      end
      vis = @vision[team]
      map.sight_from(s,height,medium==:water).each do |near|
        if above_ground && map.types[near]==:cave
          @explored[team][near]=true if delta.positive?
          next
        end
        vis[near] += delta
        if vis[near].zero?
          remember_sector(team,near) unless @dragon_views[team].key?(near)
          vis.delete(near)
        end
        if delta.positive? && vis[near]==1
          @explored[team][near]=true
          chart=@charted_deposits[team]
          @stock[near]&.any?(&:positive?) ? chart[near]=true : chart.delete(near)
        end
      end
    end

    def detector(seat,s,delta)
      seen=@detection[@teams[seat]]
      ([s]+map.adjacent(s)).each { |p| seen[p]+=delta; seen.delete(p) if seen[p].zero? }
    end
    def perceived?(seat,u)
      allied?(seat,u.seat) ||
        point_in_sight?(@teams[seat],u.sector,u.plot,concealed_unit?(u) && u.kind)
    end
    def concealed_unit?(u)
      u.depth_state.nil? && @tree.property(u.kind,'is_invisible','0')=='1'
    end
    def set_order(unit, order)
      end_siege(unit) if unit.order&.first==:siege && unit.order!=order
      @conversions&.delete(unit.id) if unit.order!=order
      detach_search(unit) if unit.order!=order
      release_automatic_repair(unit.id)
      release_construction_worker(unit.order[1],unit.id) if unit.order&.first==:build && unit.order!=order
      forget_shuttle(unit) if unit.order&.first==:shuttle && order&.first!=:shuttle
      release_boarding(unit) if unit.order!=order
      cancel_boarding(unit) if @boarding&.key?(unit.id)
      cancel_refit(unit) if @refits.key?(unit.id) && order&.first!=:refit
      cancel_deck_cast(unit) if @deck_casts.key?(unit.id) && order&.first!=:deck_cast
      if order
        @remaining_path.delete(unit.id)
      elsif unit.order
        @remaining_path[unit.id]=0
      end
      stationary_guard(unit) if @guarding.key?(unit.id)
      # Interrupt extraction, not movement or weapon cooldowns. No resource
      # was removed until extraction completed, so cancelling earns nothing.
      unit.ready=@tick if unit.work_node
      unit.work_node=nil
      unit.waypoints = nil
      unit.order = order
      unit.work = 0
      # A new order does not reset movement or attack cooldown.
    end

    def move(unit, to)
      medium=unit.medium
      route = map.routes_to(to,medium,@teams[unit.seat])
      s=route&.first&.[](unit.sector)
      return false unless s
      @remaining_path[unit.id]=route.last[unit.sector]
      return true if s == unit.sector
      dx,dy=unit_crossing(unit.sector,s)
      tx,ty=unit.plot.divmod(101)
      gate=medium==:land
      lane=gate ? 50+formation_offset(unit.id) : nil
      tx=dx.zero? ? (lane || tx) : (dx>0 ? 100 : 0)
      ty=dy.zero? ? (lane || ty) : (dy>0 ? 100 : 0)
      return true unless walk_to(unit,tx*101+ty,0,crossing:map.crossing(unit.sector,s))
      if %i[advance patrol focus_fire].include?(unit.order&.first)
        from = unit.sector
        lo,hi = from < s ? [from,s] : [s,from]
        directions = (@advances[[lo,hi,medium]] ||= [[],[]])
        directions[from == lo ? 0 : 1] << [unit,unit.order]
      end
      reposition(unit,s,(dx.zero? ? tx : 100-tx)*101+(dy.zero? ? ty : 100-ty))
      true
    end

    def step_sound(unit,s,crossing)
      cue = case unit.wings_folded ? nil : unit.kind
        when :rider then :hoof
        when :catapult then :siege_move
        when :boat,:destroyer,:battleship,:submarine then :sail
        when :air_transport then :transport_flight
        when :dragon,:gunship then :fly
        else
          case @map.types[s]
          when :forest,:dense_forest then :walk_forest
          when :bridge then :walk_wood
          when :pass then :walk_snow
          when :mountain then :walk_gravel
          when :marsh then :walk_mud
          when :ford,:river,:sea,:lake,:ocean then :walk_water
          else crossing==:bridge ? :walk_wood : :walk
          end
        end
      return if unit.step_at && @tick<unit.step_at
      # Original interval: half a metre at actual speed and a small
      # per-unit offset. The presentation never consumes the match RNG.
      unit.step_at=@tick+[1,(50.0/(stride(unit)*map.sector_width)+(unit.id%7)/8.0).round].max
      activity(s,cue,unit.plot,source:unit)
    end

    def reposition(unit, s, plot=unit.plot)
      @sites[unit.sector].delete(unit.id)
      unit_detector(unit,-1)
      unit_detector(unit,1,s)
      visibility(unit.seat,unit.sector,-1,unit.kind,unit.medium)
      track_claim_entry(unit,s) if @entry_claims && unit.sector!=s
      unit.previous_sector=unit.sector
      unit.sector = s
      unit.plot=plot
      @sites[s][unit.id] = unit
      update_dragon_sight(unit) if unit.kind==:dragon
      visibility(unit.seat,s,1,unit.kind,unit.medium)
    end

    # Two armies marching into each other's sector on the same logical tick
    # meet on the edge, rather than swapping places and never entering combat.
    # Independent of iteration/seat order; explicitly retreating units still
    # move normally. Resolve by edge, not Cartesian pairs of soldiers.
    def resolve_crossings
      @advances.each do |(lo,hi,_medium),(east,west)|
        next if east.empty? || west.empty?
        east_teams = east.map { |u,_| @teams[u.seat] }.uniq
        west_teams = west.map { |u,_| @teams[u.seat] }.uniq
        next if (east_teams | west_teams).size == 1
        place = ((lo+hi+@tick).even? ? lo : hi)
        straddling,other_teams = place == lo ? [east,west_teams] : [west,east_teams]
        straddling.each do |u,order|
          next unless other_teams.any? { |team| team != @teams[u.seat] }
          # Returning to the other side of the crossing must not leave the
          # unit at the opposite end of that square.
          from=u.sector; x,y=u.plot.divmod(101); dx,dy=unit_crossing(from,place)
          reposition(u,place,(dx.zero? ? x : 100-x)*101+(dy.zero? ? y : 100-y))
          # This column stayed on its own side of the border. Neither
          # the failed crossing nor the correction counts as an arrival.
          @claim_arrivals&.delete(u.id)
          u.order = order if place != order[1] || order.first==:patrol
        end
      end
      @advances.clear
    end

    def damaged_building?(site)
      site && !site.unfinished && BUILDINGS.key?(site.kind) && site.hp<maximum_health(site)
    end
    def repair_target(unit,sites)
      sites.select { |v| damaged_building?(v) && map.next_step(unit.sector,v.sector,:land,@teams[unit.seat]) }.
        min_by { |v| [map.distance(unit.sector,v.sector),v.id] }
    end
    def movement_waits_for_combat?(unit,doing)
      # An ordinary destination waits for an active fight; a priority
      # destination explicitly disengages. Release the order immediately
      # when the actual opponent (including a building) dies or vanishes.
      (doing[0]==:move || doing[0]==:position) && unit.engaged_until && unit.engaged_until>=@tick &&
          !@imperative_orders[unit.id].equal?(doing) && (v=@entities[unit.engaged_id]) &&
          !ignore_passive_building?(unit,v) &&
          !v.aboard && !allied?(unit.seat,v.seat) && visible?(unit.seat,v.sector) && perceived?(unit.seat,v) &&
          (v.medium!=:air || @weapons[unit.kind]&.air) && !blocked_focus?(unit,v.sector,v.kind)
    end

    def do_work(unit,doing=unit.order)
      task, target, material = doing
      return if movement_waits_for_combat?(unit,doing)
      case task
      when :fold_wings,:spread_wings then finish_wings(unit,task==:fold_wings) if @tick>=target
      when :siege then siege_work(unit)
      when :search then search_work(unit)
      when :scout
        # Reconnaissance and an explicit disengagement remain non-combat
        # assignments on arrival too, until the commander gives a new order.
        move(unit,target) unless unit.sector==target
      when :cast
        @arriving_casters<<unit
      when :tend
        tend_sector(unit, target, doing)
      when :block
        return travel(unit,target) unless unit.sector==target
        unless @guarding[unit.id]
          dx,dy=unit_crossing(target,material)
          return unless walk_to(unit,Terrain.point(dx*49,dy*49))
          stationary_guard(unit,[target,material].minmax)
        end
      when :focus_fire
        if (id=doing[3])
          v=@entities[id]
          return set_order(unit,nil) unless v && !v.aboard && !allied?(unit.seat,v.seat) && visible?(unit.seat,v.sector) && perceived?(unit.seat,v)
          return set_order(unit,nil) if v.medium==:air && !@weapons[unit.kind].air
          unit.order[1]=target=v.sector
        end
        return set_order(unit,nil) if blocked_focus?(unit,target,material)
        return if unit.engaged_until && unit.engaged_until>=@tick
        return approach_attack(unit,target,material,doing[3]) unless unit.sector==target
        @targets_here||={}
        air=@weapons[unit.kind].air
        key=[unit.seat,target,material,air]
        unless @targets_here.key?(key)
          @targets_here[key]=@sites[target].each_value.any? { |v| v.kind==material && (air || v.medium!=:air) && !allied?(unit.seat,v.seat) && perceived?(unit.seat,v) }
        end
        set_order(unit,nil) unless @targets_here[key]
      when :position
        return travel(unit,target) unless unit.sector==target
        set_order(unit,nil) if walk_to(unit,material)
      when :patrol
        return if unit.engaged_until && unit.engaged_until >= @tick
        if unit.sector==target
          return unless walk_to(unit,gathering_point(unit),metres(0.5))
          target,material=material,target
          unit.order=[:patrol,target,material]
        end
        unit.order=nil unless travel(unit,target)
      when :move,:advance
        return if task == :advance && unit.engaged_until && unit.engaged_until >= @tick
        # Do not consume a waypoint until the position survives the previous
        # tick's encounter on an edge. No extra waiting tick between legs.
        if unit.sector==target
          return unless walk_to(unit,gathering_point(unit),metres(0.5))
          return set_order(unit,nil) unless unit.waypoints
          target=unit.waypoints.shift
          unit.waypoints=nil if unit.waypoints.empty?
          unit.order=[task,target]
        end
        set_order(unit,nil) unless travel(unit,target)
      when :gather
        gather_resources(unit, target, material, doing)
      when :build
        work_on_building(unit, target)
      when :repair_all
        continue_repairs(unit, target)
      when :repair
        repair_unit(unit, target)
      when :load,:load_all,:unload,:deliver,:return_delivery then transport_work(unit,task,target,material)
      when :shuttle then drive_shuttle(unit,target,material)
      when :board_wait then drive_boarding(unit)
      when :embark then approach_boarding(unit,target)
      end
    end



    # Post garrisons step out. Passengers still aboard after any rescue are lost.
    def release_passengers(u,killer)
      @passengers.delete(u.id)&.each_key do |id|
        rider=@entities[id]
        next unless rider
        if (TROOPS[u.kind]&.last || :land)==:land
          leave_rune(rider,u)
          # As in an ordinary unload: stand where the post stood and wait one
          # tick. A fixed post never left the sector, so no claim entry.
          rider.aboard,rider.embarked_at,rider.sector,rider.plot,rider.ready=nil,nil,u.sector,u.plot,@tick+1
          @sites[u.sector][id]=rider
          @sector_dirty[u.sector]=true if @sector_dirty
          visibility(rider.seat,u.sector,1,rider.kind)
          unit_detector(rider,1)
        else
          rider.sector,rider.plot=u.sector,u.plot
          kill(rider,killer:killer,passenger_loss:true)
        end
      end
    end

    def kill(u,cancelled:false,killer:nil,passenger_loss:false,silent:false)
      return unless @entities.key?(u.id)
      # A passenger keeps its boarding position; report the vehicle's place.
      where=@entities[u.aboard] || u
      claim_casualty(u) if @claim_watch && !cancelled
      stop_assembly(u.id)
      @mounted.delete(u.id)
      @unpaid_sites&.delete(u.id)
      forget_conversion(u)
      forget_abandonment(u)
      detach_search(u)
      @repeat_search&.delete(u.id)
      release_automatic_repair(u.id)
      @repair_rescues.delete(u.id)
      release_construction_worker(u.order[1],u.id) if u.order&.first==:build
      record_neutralization(u,killer) unless cancelled || passenger_loss
      forget_shuttle(u)
      leave_shuttle(u.id)
      release_boarding(u)
      cancel_boarding(u)
      forget_fleet_unit(u)
      if u.kind==:submarine
        @depth_changes.delete(u.id)
        rescue_submarine_passengers(u) if !cancelled && u.depth_state==:surfaced && @passengers.key?(u.id)
      end
      forget_magic_unit(u)
      leave_formation(u)
      @remaining_path.delete(u.id)
      release_number(u)
      if !cancelled && TROOPS.key?(u.kind) && u.kind!=:dragon
        owned_effect(u.seat,where.sector,where.plot,:own_loss,:other_loss,source:u)
      end
      unless cancelled || u.unfinished
        @scores[u.seat][BUILDINGS.key?(u.kind) ? 4 : 3]+=1
        @scores[killer][2]+=1 if killer && !allied?(killer,u.seat) && TROOPS.key?(u.kind)
      end
      stationary_guard(u) if @guarding.key?(u.id)
      clear_order_queue(u.id)
      @imperative_orders.delete(u.id)
      if !silent && !u.aboard && TROOPS.key?(u.kind) && @tree.property(u.kind,'corpse','1')!='0'
        (@corpses[u.sector] ||= []) << [u.seat,u.kind,@tick+1200,u.plot]
      end
      @healers.delete(u.id)
      if u.kind==:dragon
        clear_dragon_sight(u)
        @growing_dragons&.delete(u.id)
      end
      @regenerating.delete(u.id)
      @summons.delete(u.id)
      @passengers[u.aboard]&.delete(u.id) if u.aboard
      refresh_barrier(@entities[u.aboard]) if u.aboard
      refresh_rune(@entities[u.aboard]) if u.aboard && @entities[u.aboard]
      @free_plots[u.sector] << u.plot if u.on_meadow
      if @tree.property(u.kind,'is_buildable_on_exits_only')=='1'
        @barriers&.delete_if { |(a,b),v| v.equal?(u) && (map.barrier(a,b,nil); true) }
      end
      forget_upgrade(u.id)
      @entities.delete(u.id)
      @owned[u.seat].delete(u.id)
      @roster_versions[u.seat] += 1
      @roster_indexes[u.seat] = nil
      unless u.aboard
        @sites[u.sector].delete(u.id)
        visibility(u.seat,u.sector,-1,u.kind,u.medium)
        unit_detector(u,-1)
      end
      release_passengers(u,killer)
      if BUILDINGS.key?(u.kind)
        decommission(u) unless u.unfinished
      else
        @economies[u.seat].release_unit(u.places)
      end
      notice(u.seat, :lost, where.sector, u.kind,where.plot) unless cancelled || passenger_loss
    end
  end
end
