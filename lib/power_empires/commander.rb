# frozen_string_literal: true
require_relative 'world'
require_relative '../game_random'
require_relative 'scouting'
require_relative 'commander_development'
require_relative 'commander_economy'
require_relative 'commander_tactics'
require_relative 'commander_magic'
require_relative 'commander_fortifications'
require_relative 'commander_detection'
require_relative 'commander_shuttle'
require_relative 'commander_tempo'
require_relative 'commander_stronghold'

module GameRoomPowerEmpires
  # The same seat boundary as a human. Never give the strategy a world
  # object, the opponent's starting position, holdings or its orders.
  class Seat
    attr_reader :width, :height
    def initialize(world, seat)
      raise ArgumentError unless world.summary(seat)
      @world, @seat, @width, @height = world, seat, world.map.width, world.map.height
    end
    def summary; @world.summary(@seat); end
    def roster; @world.roster(@seat); end
    def survey(s); @world.survey(@seat, s); end
    def number; @seat; end
    def unit_number(id); @world.unit_number(@seat,id); end
    def distance_to_goal(id); @world.distance_to_goal(@seat,id); end
    def saved_groups; @world.saved_groups(@seat); end
    def tree; @world.tree; end
    def computer_control; @world.computer_control(@seat); end
    def objects(s); @world.published_objects(@seat,s); end
    def available_claims; @world.available_claims; end
    def automation_flags(id); @world.automation_flags(@seat,id); end
    def find_sector(from,kind,step); @world.find_sector(@seat,from,kind,step); end
    def unit_mana(id); @world.unit_mana(@seat,id); end
    def owned_point(id); @world.owned_point(@seat,id); end
    def barrier_exits; @world.owned_barrier_exits(@seat); end
    def target_point(sector,id); @world.target_point(@seat,sector,id); end
    def visible_sectors; @world.visible_sectors(@seat); end
    def factory(id); @world.factory(@seat, id); end
    def order_confirmation; @world.order_confirmation(@seat); end
    def fleet_status(id); @world.fleet_status(@seat,id); end
    def technologies; @world.technologies(@seat); end
    def original_board?; @world.original_board?; end
    def neutral_stage?; @world.neutral_stage?(@seat); end
    def player_count; @world.player_count; end
    def sector_metres; @world.map.sector_width; end
    def can_build?(kind,sector); @world.can_plan_build?(@seat,kind,sector); end
    def build_choices(sector); @world.build_choices(@seat,sector); end
    def repair_condition(id); @world.repair_condition(@seat,id); end
    def repairs_funded?(ids,reserve,steps); @world.repairs_funded?(@seat,ids,reserve,steps); end
    def can_train?(kind); @world.can_plan_train?(@seat,kind); end
    def producer_trains?(kind,type); @world.trainable?(@seat,kind,type); end
    def stranded?(ignore_sites:false)
      # The current referee resolves a loss for humans and bots alike.
      return false if !ignore_sites && @world.survival_rules?
      @world.stranded?(@seat,ignore_sites:ignore_sites)
    end
    def allied?(seat); @world.allied?(@seat, seat); end
    def order(kind, ids, target = nil)
      @world.command(@seat, summary[:sequence]+1, kind, ids, target)
    end
  end

  # A human gives each order through a menu. A planning pass may therefore
  # issue only a limited number of accepted orders; the rest wait for the
  # next pass, which re-reads the field anyway. Surrender is never held back.
  # A human sends several workers to one mine as a single group order, so
  # orders of one kind to the same target in a pass cost one decision.
  class OrderBudget
    def initialize(seat); @seat,@left,@given=seat,nil,{}; end
    def refill(count); @left=count; @given.clear; end
    def order(kind,ids,target=nil)
      decision=[kind,target]
      grouped=@given.key?(decision)
      return :busy if @left && @left<=0 && kind!=:resign && !grouped
      result=@seat.order(kind,ids,target)
      if @left && result==:ok && !grouped
        @left-=1
        @given[decision]=true
      end
      result
    end
    def method_missing(name,...); @seat.public_send(name,...); end
    def respond_to_missing?(name,include_private=false); @seat.respond_to?(name,include_private); end
  end

  class Commander
    include CommanderDevelopment
    include CommanderEconomy
    include CommanderTactics
    include CommanderMagic
    include CommanderFortifications
    include CommanderDetection
    include CommanderShuttle
    include CommanderTempo
    include CommanderStronghold
    INTERVAL = {easy: 24, normal: 16, hard: 10}.freeze
    # Accepted orders per planning pass. Unlimited passes peaked at 13-14 on
    # every level (bot against bot, crossroads, highlands and kel6).
    ORDER_BUDGET = {easy: 6, normal: 8, hard: 10}.freeze
    # Simulation ticks, not wall time. Defence and the civilian economy do
    # not stop during the opening. Expedition membership is deterministic
    # and is reconstructed by the ordinary host-transfer replay.
    PACE = {easy: [960,360,2], normal: [480,180,4], hard: [180,80,8]}.transform_values(&:freeze).freeze

    # One planning pass on this commander's own view. Never retained between ticks.
    Turn = Struct.new(:economy, :tick, :units, :orcs, :hall, :fort, :farm, :worker, :foot, :base, :home,
      :visible, :island, :coast, :sea_plan, :isolated, :flight, :kinds, :workers, :tech, :spell_route,
      :air_port, :forts, :army, :builder, :available, :gatherers, :exhausted, :militia, :boats,
      :saving,:siege_front,:development_build,:development_recruit,:home_threat,:quarries,:repair_sites,:air_blockade,:local_jobs,keyword_init: true)
    private_constant :Turn

    # Everyone makes the opening decision at tick zero. Spread the next
    # pass over one planning interval and retain the original cadence.
    # Rotate the slot order by match seed, independently of the bot RNG.
    def self.planning_slots(seats,seed)
      return {} if seats.size<3
      seats.sort.rotate(seed.to_i%seats.size).each_with_index.to_h { |seat,i| [seat,[i,seats.size]] }
    end

    def initialize(seat, difficulty: :normal, seed: 0, scripted:false,strategy:scripted ? 1 : 15,slot:nil)
      @strategy=strategy
      # Scripted campaign opponents keep the pace their missions were tuned for.
      @budget=ORDER_BUDGET.fetch(difficulty) unless scripted
      @seat = @budget ? OrderBudget.new(seat) : seat
      seat.computer_control if seat.respond_to?(:computer_control)
      @interval = INTERVAL.fetch(difficulty)
      @phase=strategy>=13 && slot ? slot[0]*@interval/slot[1] : 0
      @level=difficulty
      # Explicit attacks in map triggers still fire at their authored time.
      # An easy autonomous campaign opponent gets the same quiet opening.
      @pace=PACE.fetch(difficulty) unless scripted && difficulty!=:easy
      @next_wave=@pace&.first
      @expedition={}
      @rng = Random.new(seed)
      @next = 0
      @enemy, @deposits, @bad_goals = {}, {}, {}
      @chart=Scouting.new(seat.width,seat.height)
      @landed,@ports={},{}
      @rally_since={}
      @air_routes={}
      @scouts={}; @operations={}; @contact_counts={}; @scout_cooldown={}
    end

    def update
      economy = @seat.summary
      tick = economy[:tick]
      return if economy[:outcome] || tick < @next
      @planning_tick=tick
      @seat.refill(@budget) if @budget
      @next = tick + @interval + @phase
      @phase=0
      units = @seat.roster
      return if units.empty?
      unless units.any? { |u| World::TROOPS.key?(u[1]) }
        return @seat.order(:resign,[]) if @seat.stranded?
        # A site cannot finish without a builder. Reclaim one at a time,
        # only when no other recovery or defence is left, to fund a worker.
        if @strategy>=2 && (site=units.find { |u| u[4] }) && @seat.stranded?(ignore_sites:true)
          return @seat.order(:cancel_job,[site[0]],:construction)
        end
      end
      turn = Turn.new(economy: economy, tick: tick, units: units)
      turn.orcs=turn.units.any? { |u| [:peon,:great_hall].include?(u[1]) }
      turn.hall,turn.fort,turn.farm,turn.worker,turn.foot=turn.orcs ? %i[great_hall orc_barracks pig_farm peon grunt] : %i[hall barracks farm worker infantry]
      turn.base = turn.units.find { |u| [turn.hall,:keep,:castle].include?(u[1]) && !u[4] }
      turn.home = (turn.base || turn.units.first)[2]
      survey_front(turn)
      if @strategy>=12
        turn.air_blockade=@contact_counts.any? do |s,types|
          next false unless turn.island.key?(s) && @deposits[s]&.any?(&:positive?)
          types.sum { |k,n| World::TROOPS[k]&.last==:air && kind_power(k).positive? ? n : 0 }>=3
        end
        turn.local_jobs={} if turn.air_blockade
      end
      # Project objectives are public. No knowledge of the neutral roster,
      # undiscovered routes or other players' positions is needed.
      @objectives=if @strategy>=13 && @seat.respond_to?(:available_claims)
        @seat.available_claims.select do |_,_,mode,_,progress,required|
          !mode || %w[hold power].include?(mode) || progress>=required
        end
      else
        []
      end
      stage=plan_stronghold(turn)
      mark_camp_zone(turn)
      # Contacts and charted roads stay fixed for the rest of this pass.
      @route_safety={}
      if stage
        # The force is paid for with gold from the whole map, much of it
        # unseen, and a town hall needs a deposit in sight.
        scout_front(turn)
        research_for_storm(turn)
      else
        plan_expeditions(turn)
      end
      plan_quarries(turn) if @strategy>=9 && turn.economy.key?(:stone)
      plan_construction(turn)
      # Account for paid recruits before budgeting repairs. Leave other
      # turns and historical command journals in their original order.
      turn.repair_sites=damaged_sites(turn) if @strategy>=10
      recruit_first=turn.repair_sites&.any?
      recruit_forces(turn) if recruit_first
      assign_workers(turn)
      recruit_forces(turn) unless recruit_first
      maintain_magic_defence(turn) if @strategy>=3
      staff_fortifications(turn) if @strategy>=3
      deploy_forces(turn)
    end

    private
    # Reconnaissance and investments of an ordinary, two-sided war.
    def plan_expeditions(turn)
      scout_front(turn) if @strategy>=3
      plan_summons(turn)
      plan_army_research(turn)
      plan_magic_defence(turn) if @strategy>=3
      plan_detection(turn)
      plan_fleet_refits(turn)
      plan_fortifications(turn) if @strategy>=3
    end

    def survey_front(turn)
      turn.visible=@seat.visible_sectors
      players=@seat.player_count if @strategy>=13 && @seat.respond_to?(:player_count)
      turn.visible.each do |s|
        observed = @seat.survey(s)
        @chart.observe(s,observed,turn.tick)
        @deposits[s] = observed.fetch(:deposits)
        hostile = active_hostile_counts(s,observed.fetch(:counts))
        @contact_counts[s]=hostile.each_with_object(Hash.new(0)) { |((_owner,k),n),h| h[k]+=n } if @strategy>=3
        if hostile.empty?
          @enemy.delete(s)
        else
          @enemy[s] = [turn.tick, hostile.any? { |(_owner,k),_v| World::BUILDINGS.key?(k) },
            hostile.any? { |(_owner,k),_v| World::TROOPS[k]&.last == :air },
            hostile.sum { |(_owner,k),n| World::TROOPS[k] && !World::WORKERS.include?(k) ? n : 0 },
            hostile.any? { |(_owner,k),_| %i[hall keep castle great_hall tower].include?(k) },
            hostile.sum { |(_owner,k),n| FORTIFICATIONS.include?(k) ? n : 0 },
            players && hostile.any? { |(owner,_),_| owner.is_a?(Integer) && owner<players }]
        end
      end
      # A neutral camp stays where it is. Once it is the only goal left,
      # remember it even without a building.
      @neutral_goal=@strategy>=13 && @seat.respond_to?(:neutral_stage?) && @seat.neutral_stage?
      @enemy.delete_if { |_s,e| !e[1] && turn.tick-e[0]>80 &&
        !(e[6]==false && (@neutral_goal || @strategy>=15 && e[3]>=CommanderStronghold::STRONG_CAMP)) }
      @contact_counts.select! { |s,_| @enemy.key?(s) } if @strategy>=3
      turn.home_threat=@enemy.any? { |s,e| distance(s,turn.home)<=1 && e[3].to_i.positive? }
      @bad_goals.delete_if { |_s, expiry| turn.tick >= expiry }
      @chart.begin_turn(turn.units,turn.tick)
      turn.island=@chart.travelled(:land,turn.home)
      turn.coast=turn.island.keys.any? { |s| @chart.adjacent(s).any? { |a| @chart.wet[a] } }
      turn.sea_plan=turn.base && !turn.orcs && turn.coast && @enemy.keys.none? { |s| turn.island.key?(s) } &&
        (turn.island.size<12 || @chart.frontier(turn.island,:land).empty?)
      # A landlocked plateau may have neither a road nor a harbour. The map
      # is not stuck: develop flight using the same visible choices as a human.
      blocked_front=turn.island.keys.any? { |s| !Array(@chart.blocked_exits[s]).empty? }
      turn.isolated=!blocked_front && turn.base && !turn.orcs && !turn.sea_plan && @seat.original_board? &&
        @chart.frontier(turn.island,:land).empty? && @enemy.keys.none? { |s| turn.island.key?(s) } &&
        turn.island.size<@seat.width*@seat.height
      turn.flight=turn.isolated || (!turn.orcs && turn.units.any? { |u| u[1]==:lair })
      turn.kinds=turn.units.map { |u| u[1] }.tally
      turn.workers = turn.units.select { |u| u[1] == turn.worker }
      turn.workers.reject! { |u| shuttle_worker?(u) } if @shuttle_workers
      mages=(turn.kinds[:mage] || @spell_wave && turn.kinds[:tower]) && !turn.kinds[:lair] && (turn.isolated || turn.kinds[:workshop] || @spell_wave)
      turn.tech=@seat.technologies
      turn.spell_route=mages && (turn.tech[:available].include?(:summon_dragon) || turn.tech[:known].include?(:summon_dragon))
      turn.air_port=turn.spell_route && turn.isolated && !turn.kinds[:workshop] && turn.tech[:known].include?(:summon_dragon)
    end

    def plan_army_research(turn)
      return develop_army(turn) if @strategy>=2
      return if !turn.base || turn.tick<(@research_next || 240) || @level==:easy
      @research_next=turn.tick+120
      wishes=[]
      wishes.concat(%i[shafts incendiary longbows leathers]) if turn.kinds.fetch(:archer,0)+turn.kinds.fetch(:dark_archer,0)>=3
      wishes.concat(%i[steel mail]) if turn.kinds.fetch(:infantry,0)+turn.kinds.fetch(:rider,0)>=3
      wishes.concat(%i[hull fireproof]) if FleetRules::SHIPS.sum { |k| turn.kinds.fetch(k,0) }>=2
      wishes.concat(%i[air_hull air_fireproof air_positions]) if turn.kinds.fetch(:air_transport,0)>=2
      wishes.each do |tech|
        next unless turn.tech[:available].include?(tech) && !turn.tech[:known].include?(tech)
        lab,gold,wood=Development::TECH.fetch(tech)
        next unless turn.economy[:gold]>=gold+12 && turn.economy[:wood]>=wood+10
        building=turn.units.find { |u| u[1]==lab && !u[4] && !u[5] }
        next unless building
        break if @seat.order(:research,[building[0]],tech)==:ok
      end
    end

    def plan_fleet_refits(turn)
      return if (@level==:easy && @strategy<3) || turn.tick<(@refit_next || (@level==:easy ? 960 : 240))
      @refit_next=turn.tick+120
      turn.units.each do |row|
        next if row[4] || row[5] || @enemy.keys.any? { |s| distance(s,row[2])<=1 }
        eligible=FleetRules.equipment(row[1]) & turn.tech[:known]
        next if eligible.empty?
        status=@seat.fleet_status(row[0])
        tech=(eligible-status[:equipment]).first
        next unless tech
        g,w=FleetRules.retrofit_price(row[1],tech)
        next unless turn.economy[:gold]>=g+12 && turn.economy[:wood]>=w+10
        if @seat.order(:refit,[row[0]],tech)==:ok
          row[5]=[:refit,tech]
          break
        end
      end
    end

    def attack_known_barrier(units,reach,turn)
      blocked=reach.keys.flat_map { |s| Array(@chart.blocked_exits[s]).map { |to| [s,to] } }
      return false if blocked.empty?
      candidates=blocked.flatten.uniq.select { |s| turn.visible.include?(s) }.flat_map { |s| @seat.objects(s).map { |r| [s,r] } }
      victim=candidates.select { |s,r| r[0]==0 && !@seat.allied?(r[2]) && %i[earthwork wall massive_wall gate massive_gate].include?(r[3]) }.
        min_by { |s,r| [distance(units.first[2],s),r[1]] }
      return false unless victim
      s,row=victim; target=[s,row[3],row[1]]
      changed=units.reject { |u| u[5]==[:focus_fire,*target] }
      return true if changed.empty?
      accepted=false
      changed.each_slice(64) { |group| accepted=true if @seat.order(:focus_fire,group.map(&:first),target)==:ok }
      accepted
    end

    def plan_summons(turn)
      if turn.spell_route
        if turn.tech[:spells].include?(:summon_dragon)
          # The same mana takes 150 game seconds to recover. Gather allied
          # summons into a wave instead of losing a pair to the same defenders
          # every few seconds. Each decision uses only the commander's own mages.
          if turn.tick>=(@spell_wave || 0)
            ready=turn.units.select { |u| u[1]==:mage && !u[4] && !%i[embark aboard].include?(u[5]&.first) }
            cast=ready.count { |u| @seat.order(:cast,[u[0]],[:summon_dragon,u[2]])==:ok }
            if turn.air_blockade && cast.positive?
              # Only the new dragons created by our own successful casts
              # have limited lifetimes. Never spend a trained dragon this way.
              prior=turn.units.to_h { |u| [u[0],true] }
              @summoned_flight=(@summoned_flight || {}).select { |id,_| prior.key?(id) }
              @seat.roster.each { |u| @summoned_flight[u[0]]=true if u[1]==:dragon && !prior[u[0]] }
            end
            @spell_wave=turn.tick+(cast.positive? ? 600 : 60)
          end
        elsif turn.tech[:researching].none? { |_,(k,_)| k==:summon_dragon } && turn.economy[:gold]>=(spell_cost=Development::TECH.fetch(:summon_dragon)[1])
          # An opening without a hall has no way to deposit mined gold. Pay
          # for a reachable, legal first hall before an optional spell.
          needs_hall=!turn.base && !turn.kinds[turn.hall] && !turn.workers.empty? &&
            turn.visible.any? { |s| turn.island.key?(s) && @seat.can_build?(turn.hall,s) }
          reserve=needs_hall ? World::BUILDINGS.fetch(turn.hall)[0] : 0
          lab=turn.units.find { |u| u[1]==:tower && !u[4] && !turn.tech[:researching].key?(u[0]) }
          @seat.order(:research,[lab[0]],:summon_dragon) if lab && turn.economy[:gold]-reserve>=spell_cost
        end
      end
    end

    def plan_construction(turn)
      turn.forts = turn.units.select { |u| u[1] == turn.fort && !u[4] }
      turn.army = turn.units.select { |u| !World::WORKERS.include?(u[1]) && (stats=World::TROOPS[u[1]]) && stats[1]>0 && !u[4] }
      turn.builder = turn.workers.reject { |u| u[5]&.first == :build || @strategy>=3 && (@scouts.key?(u[0]) || %i[aboard embark repair repair_all].include?(u[5]&.first)) }.min_by { |u| [u[5] ? 1 : 0, distance(u[2],turn.home)] }
      turn.available = turn.economy[:housing] - turn.economy[:reserved] - turn.economy[:in_use]
      construct = if !turn.base && turn.units.none? { |u| u[1] == turn.hall }
        turn.hall
      elsif turn.forts.empty? && turn.units.none? { |u| u[1] == turn.fort }
        # On the quarry opening, buying barracks first leaves less than
        # the price of a second worker. Start the miners before building.
        turn.fort unless staffing_quarry?(turn)
      elsif turn.air_port && turn.base[1]!=:hall && turn.workers.any? && @seat.can_train?(:air_transport)
        :workshop
      elsif turn.available <= (@strategy>=3 ? 3 : 1) && turn.units.none? { |u| u[1] == turn.farm && u[4] } &&
          (!turn.economy[:housing_limit] || turn.economy[:housing]<turn.economy[:housing_limit])
        turn.farm
      elsif !turn.orcs && !turn.kinds.key?(:mill)
        :mill
      elsif @stronghold && storm_building(turn)
        storm_building(turn)
      elsif turn.development_build
        turn.development_build
      elsif !turn.orcs && turn.kinds.fetch(:archer,0)>=4 && !turn.kinds.key?(:forge)
        :forge
      elsif !turn.orcs && turn.island.keys.any? { |s| !Array(@chart.blocked_exits[s]).empty? } && !turn.kinds.key?(:workshop)
        :workshop
      elsif (turn.sea_plan || harbour_for_gold?(turn)) && turn.units.none? { |u| u[1]==:shipyard }
        :shipyard
      elsif turn.isolated && !turn.spell_route && !turn.kinds.key?(:lair)
        if !turn.kinds.key?(:forge) then :forge
        elsif !turn.kinds.key?(:stables) then :stables
        elsif turn.base[1]==:castle then :lair end
      end
      mine_site=nil
      if @strategy>=3
        mine_site=expansion_site(turn) unless construct
        construct=turn.hall if mine_site
      elsif !construct && turn.base && !turn.orcs && turn.workers.size>=3 && !turn.isolated && !turn.sea_plan && turn.economy[:gold]>=World::BUILDINGS.fetch(turn.hall)[0]+5
        stores=turn.units.select { |u| [turn.hall,:keep,:castle].include?(u[1]) }.map { |u| u[2] }
        home_gold=turn.island.keys.any? { |s| @deposits[s]&.first.to_i>=20 && stores.any? { |v| distance(v,s)<=1 } }
        unless home_gold
          mine_site=turn.visible.select { |s| turn.island.key?(s) && @deposits[s]&.first.to_i>=24 && mine_danger(s).zero? &&
            stores.none? { |v| distance(v,s)<=1 } && @seat.can_build?(turn.hall,s) }.min_by { |s| [turn.island[s],s] }
          construct=turn.hall if mine_site
        end
      end
      if construct && turn.builder && affordable?(turn.economy,World::BUILDINGS.fetch(construct))
        # A paid foundation may still be travelling with its workers. Its
        # own roster order describes the plan without exposing unseen sites.
        if turn.workers.any? { |u| u[5]&.first==:build && u[5][2]==construct }
          turn.builder=nil
          return
        end
        land=@chart.travelled(:land,turn.builder[2])
        planned=@strategy>=3 && @fortification_plan&.first==construct ? @fortification_plan : nil
        target = mine_site || planned&.[](1) || (construct==:rune_circle && @strategy>=3 ? @magic_site : nil) || turn.visible.sort_by { |s| [land.fetch(s,10000),distance(turn.home,s),s] }.find do |s|
          land.key?(s) && !@enemy.key?(s) && @seat.can_build?(construct,s)
        end
        choice=planned && planned[2] ? planned : [construct,target]
        turn.builder = nil unless target && @seat.order(:build,[turn.builder[0]],choice) == :ok
      else
        turn.builder = nil
      end
      # Repair an abandoned work site if its original builder was killed.
      assigned = turn.workers.filter_map { |u| u[5][1] if u[5]&.first == :build }
      orphan = turn.units.find { |u| u[4] && !assigned.include?(u[0]) }
      spare = turn.workers.find { |u| u != turn.builder && u[5].nil? }
      if orphan && spare
        @seat.order(:resume_build,[spare[0]],orphan[0])
        turn.workers = turn.workers - [spare]
      end
    end

    def assign_workers(turn)
      return assign_economy(turn) if @strategy>=3
      turn.gatherers = turn.workers.reject { |u| u == turn.builder || u[5]&.first == :build }
      turn.exhausted=turn.economy[:gold]<Training::UNITS.fetch(turn.foot)[0] && turn.island.each_key.none? { |s| @deposits[s]&.first.to_i.positive? }
      # On a depleted land front trained soldiers may be unaffordable.
      # Workers can scout and fight too. Keep a pioneer for any new mine,
      # and never pull passengers or the builder off a working assignment.
      turn.militia=if (!@pace || turn.tick>=@pace.first) && turn.exhausted && turn.army.empty? && turn.base && !turn.forts.empty? && !turn.sea_plan && !turn.isolated
        turn.gatherers.select { |u| turn.island.key?(u[2]) && !%i[embark aboard].include?(u[5]&.first) }.drop(1)
      else
        []
      end
      turn.gatherers-=turn.militia unless turn.militia.empty?
      turn.gatherers.each_with_index do |u,i|
        next if %i[embark aboard].include?(u[5]&.first)
        resource = if !turn.base && turn.economy[:wood]<World::BUILDINGS.fetch(turn.hall)[1]
          1
        elsif turn.gatherers.size==1
          # One pioneer must not mine forever while recruitment and a port
          # wait for wood (or abandon a half-delivered load every tick).
          if turn.economy[:gold]<5 then 0
          elsif turn.economy[:wood]<10 then 1
          else turn.economy[:wood]*2<turn.economy[:gold] ? 1 : 0 end
        else
          i%3==1 || i.zero? && turn.gatherers.size==2 && turn.economy[:wood]<4 ? 1 : 0
        end
        resource=0 if @strategy>=2 && turn.economy[:wood]>=30 && turn.economy[:wood]>turn.economy[:gold]*3
        next if u[5]&.first==:gather && u[5][2]==resource && mine_danger(u[5][1]).zero?
        reach=@chart.travelled(:land,u[2])
        # A lumber mill can receive timber without a hall. Save the opening
        # gold for the hall and send one pioneer to look if the mine/wood our
        # economy needs is outside current sight; never order work in the fog.
        if i.zero? && (resource.zero? ? turn.economy[:gold]<16 : turn.economy[:wood]<16) &&
            turn.visible.none? { |s| reach.key?(s) && @deposits[s][resource].positive? && mine_danger(s).zero? }
          next if u[5]&.first==:move && reach.key?(u[5][1])
          goal=reach.keys.select { |s| !turn.visible.include?(s) && @deposits[s] && @deposits[s][resource].positive? && mine_danger(s).zero? }.
            min_by { |s| reach[s] }
          goal||=@chart.frontier(reach,:land).reject { |s| !mine_danger(s).zero? || s==u[2] }.min_by { |s| [reach[s],s] }
          next if goal && @seat.order(:move,[u[0]],goal)==:ok
        end
        [resource,1-resource].each do |r|
          site=turn.visible.select { |s| reach.key?(s) && @deposits[s][r].positive? }.min_by { |s| [mine_danger(s),reach[s]+distance(turn.home,s),s] }
          break if site && (u[5]==[:gather,site,r] || @seat.order(:work,[u[0]],[site,r])==:ok)
        end
      end
    end

    def recruit_forces(turn)
      if turn.base
        wants_worker = @strategy>=3 ? needs_worker?(turn) : turn.workers.size < 5
        repeat = @seat.factory(turn.base[0])[:repeat]
        upgrade=turn.isolated && (!turn.spell_route || turn.air_port && turn.base[1]==:hall) && !turn.kinds.key?(:lair) && !turn.workers.empty? &&
          ({hall: :keep,keep: :castle}[turn.base[1]])
        upgrade ||= :keep if @strategy>=4 && turn.base[1]==:hall && turn.development_build==:workshop
        if upgrade && turn.base[5]&.first!=:upgrade && @seat.technologies[:upgrades].fetch(turn.base[1],[]).include?(upgrade) &&
            upgrade_affordable?(turn.economy,turn.base[1],upgrade)
          production(turn.base[0],nil) if repeat
          @seat.order(:upgrade,[turn.base[0]],upgrade) unless @seat.factory(turn.base[0])[:training]
        elsif wants_worker && (turn.workers.size<2 || !turn.forts.empty? || staffing_quarry?(turn)) && turn.available > 0 && repeat != turn.worker && turn.base[5]&.first!=:upgrade
          @seat.order(@strategy>=3 ? :train_once : :train,[turn.base[0]],turn.worker)
        elsif !wants_worker && repeat
          @seat.order(:stop_training,[turn.base[0]])
        end
      end
      if turn.spell_route && turn.isolated && turn.base && !turn.workers.empty?
        # A single mage cannot sustain a raid: even after the spell is
        # learned, another 150 mana takes two and a half minutes to recover.
        turn.units.select { |u| u[1]==:tower && !u[4] }.each do |tower|
          training=@seat.factory(tower[0])
          next unless training && @seat.producer_trains?(:tower,:mage)
          extra=turn.tech[:known].include?(:summon_dragon) && (!turn.air_port || turn.economy[:gold]>=38) && turn.kinds.fetch(:mage,0)<4 && (turn.available>=3 || training[:repeat]==:mage)
          production(tower[0],extra ? :mage : nil)
        end
      end
      recruit_golems(turn) if turn.quarries
      if turn.flight && !@stronghold
        turn.units.each do |u|
          next if u[4]
          type=({lair: :dragon,workshop: :gunship})[u[1]]
          if u[1]==:workshop && turn.army.any? { |r| World::TROOPS[r[1]].last==:land } &&
              turn.kinds.fetch(:air_transport,0)<2 && (turn.isolated || (turn.kinds[:lair] && !turn.coast && turn.island.size<=3))
            type=:air_transport
          end
          if type && type!=:air_transport && @pace && turn.tick<@pace.first && turn.army.count { |r| World::TROOPS[r[1]].last==:air }>=2
            production(u[0],nil)
            next
          end
          production(u[0],turn.saving ? nil : type) if type && @seat.producer_trains?(u[1],type)
        end
      end
      recruit_siege(turn) if @strategy>=2
      turn.forts.each do |fort|
        ranged = turn.army.count { |u| u[1] == :archer }
        type = !turn.orcs && @seat.can_train?(:archer) && (@enemy.any? { |_s,(_,_,air)| air } || ranged*3 < turn.army.size) ? :archer : turn.foot
        # Reserve materials and berths for the first crossing; additional
        # infantry on just the home shore cannot finish an island game.
        type=nil if turn.sea_plan && turn.army.size>=5 && turn.units.none? { |u| u[1]==:boat }
        type=nil if (!turn.base && !turn.workers.empty?) || (turn.isolated && turn.army.count { |u| World::TROOPS[u[1]].last==:land }>=3)
        land_count=turn.army.count { |u| World::TROOPS[u[1]].last==:land }
        type=nil if @strategy<3 && @pace && !(@strategy>=2 && turn.home_threat) && ((@level==:easy && land_count>=5) || (turn.tick<@pace.first && land_count>=@pace[2]))
        type=nil if @strategy>=3 && !turn.home_threat && land_count>=army_demand(turn)
        # If only flyers can currently reach the other side, preserve the
        # price of an aircraft instead of spending the last gold on archers.
        type=nil if turn.flight && !turn.coast && @enemy.keys.none? { |s| turn.island.key?(s) } && land_count>=2
        type=nil if turn.air_blockade && type==turn.foot && !ground_incursion?(turn)
        type=nil if turn.saving
        type=storm_wants?(turn,:archer) ? :archer : nil if @stronghold && !turn.home_threat
        production(fort[0],type)
      end
      recruit_siege(turn) if @strategy<2
      yards=turn.units.select { |u| u[1]==:shipyard && !u[4] }
      turn.boats=turn.units.select { |u| u[1]==:boat && !shuttle_carrier?(u) }
      yards.each do |yard|
        type=turn.boats.empty? ? :boat : (turn.army.count { |u| u[1]==:destroyer }<2 ? :destroyer : nil)
        production(yard[0],turn.saving ? nil : type)
      end
    end

    def deploy_forces(turn)
      return deploy_adaptive(turn) if @strategy>=3
      turn.army=turn.army.reject { |u| u[5]&.first==:refit }
      turn.boats=turn.boats.reject { |u| u[5]&.first==:refit }
      field_army=turn.army+turn.militia
      if @pace
        # A visible enemy base or scout is not an invasion. Reinforcements
        # may defend an occupied friendly settlement, but never chase that
        # contact beyond the settlement during the opening.
        threatened=turn.units.filter_map { |u| u[2] if World::BUILDINGS.key?(u[1]) && @enemy.dig(u[2],3).to_i>0 }.uniq
        unless threatened.empty?
          turn.army.reject { |u| %i[embark aboard].include?(u[5]&.first) }.group_by { |u| [World::TROOPS[u[1]].last,u[2]] }.each do |(medium,at),group|
            reach=@chart.travelled(medium,at)
            dst=threatened.select { |s| reach.key?(s) }.min_by { |s| [reach[s],s] }
            march(group,dst,turn.tick) if dst
          end
        end
        return if turn.tick<@pace.first
        # On a coast with no more gold a landing party may need pioneers
        # even when the home garrison can no longer train a single soldier.
        if turn.exhausted && !turn.boats.empty?
          field_army |= turn.gatherers.drop(1)
        end
        field_army=expedition(field_army,turn.tick)
        field_army=field_army.reject { |u| threatened.include?(u[2]) || (u[5]&.first==:advance && threatened.include?(u[5][1])) } unless threatened.empty?
      end
      ferry_ids=ferry(turn.boats,turn.units,field_army,turn.home,turn.island,turn.tick,turn.exhausted)
      carriers=turn.units.select { |u| u[1]==:air_transport && u[5]&.first!=:refit && !shuttle_carrier?(u) }
      ferry_ids.merge!(airlift(carriers,turn.units,field_army,turn.home,turn.island,turn.tick)) unless carriers.empty?
      ready=field_army.reject { |u| ferry_ids[u[0]] || %i[embark aboard].include?(u[5]&.first) }
      direct_groups(turn, ready)
    end

    def direct_groups(turn, ready)
      ready.group_by { |u| [World::TROOPS[u[1]].last,u[2]] }.each do |(medium,at),here|
        reach=@chart.travelled(medium,at)
        if medium==:land && attack_known_barrier(here,reach,turn)
          next
        end
        enemy=enemy_goal(reach,at,turn.home)
        if !enemy && medium==:water && (base_goal=@enemy.find { |_,entry| entry[1] }&.first)
          # A destroyer cannot sail onto the competing town hall; escort
          # the landing and engage from water on the edge of its island.
          enemy=reach.keys.select { |s| @chart.wet[s] }.min_by { |s| [distance(s,base_goal),reach[s]] }
        end
        if enemy
          if turn.isolated && turn.spell_route && medium==:air && here.all? { |r| r[1]==:dragon }
            # Fly past skirmishers. Pick a visible summoner first; if no one is
            # currently in view, remember the enemy base, not a private target ID.
            base_goal=@enemy.keys.select { |s| reach.key?(s) && @enemy[s][4] }.min_by { |s| [reach[s],s] }
            if base_goal
              targets=@seat.objects(base_goal).select { |r| r[0]==0 && !@seat.allied?(r[2]) }
              victim=targets.min_by { |r| [%i[mage tower hall keep castle].index(r[3]) || 9,r[1]] }
              if victim && %i[mage tower hall keep castle].include?(victim[3])
                focus=[base_goal,victim[3],victim[1]]
                group=here.reject { |u| u[5]==[:focus_fire,*focus] }
                @seat.order(:focus_fire,group.map(&:first),focus) unless group.empty?
              elsif at!=base_goal
                group=here.reject { |u| u[5]==[:move,base_goal] }
                @seat.order(:modified,group.map(&:first),[:move,base_goal,2]) unless group.empty?
              end
              next
            end
          end
          # Do not feed the same group of defenders one fresh recruit every
          # training cycle. Assemble locally; never wait to defend home, or
          # forever when the rest of the army cannot afford to reinforce.
          threat=@enemy.dig(enemy,3).to_i
          threat+=@enemy.dig(enemy,5).to_i*4 if @strategy>=2
          assembly=at==turn.home || @strategy>=2 && turn.forts.any? { |u| u[2]==at }
          if !turn.flight && medium==:land && assembly && enemy!=at && threat>=3 && reach[enemy].to_i>1 && turn.base && !turn.forts.empty? &&
              turn.economy[:gold]>=Training::UNITS.fetch(turn.foot)[0] && turn.available>0 && here.size<[threat,8].min
            started=(@rally_since[medium]||=turn.tick)
            next if turn.tick-started<320
          end
          @rally_since.delete(medium) if assembly
          march(here,enemy,turn.tick)
        else
          scout=here.find { |u| u[5]&.first==:advance } || here.first
          # Seeing or visiting a destination with another unit is not arrival.
          # Keep the scout's current leg instead of reversing it every planner tick.
          next if scout[5]&.first==:advance && reach.key?(scout[5][1])
          front=@chart.frontier(reach,medium).reject { |s| s==at || @bad_goals.key?([medium,at,s]) }
          # Fallback only when something could actually have changed: do not
          # shuttle an idle garrison up and down its completely charted beach.
          front=reach.keys.select { |s| s!=at && @chart.seen.key?(s) && @chart.seen[s]<turn.tick-120 && !@bad_goals.key?([medium,at,s]) } if front.empty? && (!turn.sea_plan || medium!=:land)
          goal=GameRoomRandom.shuffle(front, random: @rng).min_by { |s| [@chart.age(s)<0 ? 0 : 1,reach[s],@chart.age(s)] }
          if goal
            group=!turn.flight && medium==:land && here.size>=4 ? [scout]+here.reject { |u| u[0]==scout[0] || u[5] }.first(3) : [scout]
            march(group,goal,turn.tick)
          end
        end
      end
    end

    def expedition(units,tick)
      alive=units.to_h { |u| [u[0],true] }
      @expedition.select! { |id,_| alive[id] }
      if tick>=@next_wave
        _,gap,size=@pace
        allowance=@level==:easy ? [size-@expedition.size,0].max : size
        # Prefer the units able to cross islands over additional infantry.
        # If a specialist is available, keep it eligible even after a full
        # easy land patrol has embarked or become stranded on a beach.
        candidates=units.reject { |u| @expedition.key?(u[0]) }
        if @level==:easy && allowance.zero? && candidates.any? { |u| World::TROOPS[u[1]].last==:air } && units.none? { |u| @expedition[u[0]] && World::TROOPS[u[1]].last==:air }
          allowance=1
        end
        if @level!=:easy && !candidates.empty?
          air=candidates.count { |u| World::TROOPS[u[1]].last==:air }
          need=air.positive? ? [3,size].min : size
          @reinforce_since ||= tick
          return units.select { |u| @expedition[u[0]] } if candidates.size<need && tick-@reinforce_since<320
          @reinforce_since=nil
        end
        chosen=candidates.sort_by { |u| [World::TROOPS[u[1]].last==:land ? 1 : 0,u[0]] }.first(allowance)
        chosen.each { |u| @expedition[u[0]]=true }
        @next_wave=tick+gap unless chosen.empty?
      end
      units.select { |u| @expedition[u[0]] }
    end
    def mine_danger(s)
      @enemy.sum { |other,(_,_,_,soldiers)| d=distance(s,other); d<=1 ? soldiers.to_i*(2-d) : 0 }
    end
    def affordable?(e,cost); e[:gold]>=cost[0] && e[:wood]>=cost[1]; end
    def upgrade_affordable?(economy,from,to)
      a,b=World::BUILDINGS.fetch(from),World::BUILDINGS.fetch(to)
      economy[:gold]>=b[0]-a[0] && economy[:wood]>=b[1]-a[1]
    end
    def production(id,type)
      return if @seat.factory(id)[:repeat]==type
      type ? @seat.order(:train,[id],type) : @seat.order(:stop_training,[id])
    end
    def enemy_goal(reach,at,home)
      @enemy.keys.select { |s| reach.key?(s) }.min_by { |s| [s==at ? 0 : 1,@enemy[s][4] ? 0 : 1,@enemy[s][1] ? 0 : 1,reach[s],distance(s,home)] }
    end
    def march(units,goal,tick)
      return if units.empty?
      first=units.first
      key=[World::TROOPS[first[1]].last,first[2],goal]
      return if @bad_goals[key]
      goal=safe_leg(key[0],key[1],goal)
      return unless goal
      units.reject { |u| u[2]==goal || u[5]==[:advance,goal] }.each_slice(64) do |group|
        @bad_goals[key]=tick+120 if @seat.order(:advance,group.map(&:first),goal)==:route
      end
    end
    # Use the same visible roster, remembered roads and legal embark/unload
    # orders as a player. Do not discover an enemy island from its spawn.
    def airlift(carriers,units,army,home,island,tick)
      return {} if advanced_opening?(tick)
      reserved={}
      carriers.each do |ship|
        next if @strategy>=14 && ship[5]&.first==:unload
        id,_,at=ship
        cargo=units.select { |u| u[5]==[:aboard,id] }
        loading=units.select { |u| u[5]==[:embark,id] }
        loading.each { |u| reserved[u[0]]=true }
        next unless loading.empty?
        if cargo.empty?
          @air_routes.delete(id)
          if @strategy>=8
            sky=@chart.travelled(:air,at)
            destination=@enemy.keys.any? { |s| !island.key?(s) && @chart.land?(s) && sky.key?(s) }
            destination&&=beatable_targets(army,island).any? { |s| !island.key?(s) && sky.key?(s) } if @strategy>=13
            next if !destination && @strategy>=13 && collect_stranded(ship,army,reserved,sky)
            # A beatable enemy on this land is a destination as well: the
            # aircraft sets troops down behind its walls.
            if @strategy>=15 && !destination && beatable_targets(army,island).empty?
              explore_by_air(ship,sky,home)
              next
            end
            next unless destination || @chart.frontier(sky,:air).any? { |s| s!=at }
          end
          if at!=home
            @seat.order(:move,[id],home) unless ship[5]==[:move,home]
            next
          end
          room=World::TRANSPORT.fetch(ship[1])
          troops=army.reject { |u| reserved[u[0]] || %i[embark aboard].include?(u[5]&.first) }.
            select { |u| World::TROOPS[u[1]].last==:land && island.key?(u[2]) }.
            sort_by { |u| [u[1]==:mage ? 0 : 1,u[2]==home ? 0 : 1,u[0]] }.select do |u|
              vol=World::VOLUME.fetch(u[1]); next if vol>room
              room-=vol; true
            end
          if troops.any? && @seat.order(:embark,troops.map(&:first),id)==:ok
            troops.each { |u| reserved[u[0]]=true }
          end
          next
        end
        sky=@chart.travelled(:air,at)
        goal=@air_routes[id]
        if !goal && @strategy>=13
          goal=landing_goal(at,island,sky,army+cargo)
          @air_routes[id]=goal if goal
        end
        unless goal || @strategy>=13
          enemy=@enemy.keys.select { |s| !island.key?(s) && @chart.land?(s) }.min_by { |s| [@enemy[s][1] ? 0 : 1,distance(home,s),s] }
          if enemy
            shore=@chart.travelled(:land,enemy)
            goal=shore.keys.select { |s| sky.key?(s) && @chart.land?(s) && !island.key?(s) }.
              min_by { |s| [@enemy.key?(s) ? 1 : 0,shore[s],sky[s],s] }
            @air_routes[id]=goal if goal
          end
        end
        if goal && at==goal
          @air_routes.delete(id) if @seat.order(:unload,[id],goal)==:ok
        else
          unless goal
            goal=@chart.frontier(sky,:air).reject { |s| s==at }.min_by { |s| [@chart.age(s),sky[s],s] }
          end
          if !goal && @strategy>=8
            # A completed survey or an opened land route must not imprison
            # the loaded troops forever. Use only observed, peaceful land.
            safe=sky.keys.select { |s| @chart.land?(s) && !@enemy.key?(s) && mine_danger(s).zero? }
            goal=safe.min_by { |s| [s==at ? 0 : 1,sky[s],s] }
            if goal==at
              @seat.order(:unload,[id],at)
              next
            end
          end
          @seat.order(:move,[id],goal) if goal && ship[5]!=[:move,goal]
        end
      end
      reserved
    end
    # Nobody boards without a landing in sight. An empty carrier looks for
    # one along the edge of the explored sky, then waits at home.
    def explore_by_air(ship,sky,home)
      id,_,at=ship
      frontier=@chart.frontier(sky,:air).reject { |s| s==at || @enemy.key?(s) || mine_danger(s).positive? }
      return if ship[5]&.first==:move && ship[5][1]!=at && frontier.include?(ship[5][1])
      goal=frontier.min_by { |s| [sky[s],s] } || home
      @seat.order(:move,[id],goal) unless at==goal || ship[5]==[:move,goal]
    end

    # Known enemy positions the whole army could take. A neutral guard of a
    # hundred dragons is not a destination for a handful of archers.
    def beatable_targets(army,island)
      power=[force_power(army.select { |u| World::TROOPS[u[1]]&.last==:land }),1.0].max
      # A catapult outranges towers: a base held only by buildings falls to it.
      siege=army.any? { |u| u[1]==:catapult }
      @enemy.keys.select { |s| @chart.land?(s) && (hostile_power(s,:land)<=power*1.5 || siege && @enemy[s][1] && @enemy[s][3].to_i.zero?) }
    end

    # Where a loaded carrier sets its troops down: beside a beatable enemy,
    # preferably off the home island, otherwise back on home ground. Never
    # tour the map with an army on board.
    def landing_goal(at,island,sky,army)
      targets=beatable_targets(army,island)
      away=targets.reject { |s| island.key?(s) }
      enemy=(away.empty? ? targets : away).min_by { |s| [@enemy[s][1] ? 0 : 1,distance(at,s),s] }
      if enemy
        shore=@chart.travelled(:land,enemy)
        goal=shore.keys.select { |s| sky.key?(s) && @chart.land?(s) }.
          min_by { |s| [@enemy.key?(s) ? 1 : 0,shore[s],sky[s],s] }
        return goal if goal
      end
      island.keys.select { |s| sky.key?(s) && @chart.land?(s) }.min_by { |s| [s==at ? 0 : 1,sky[s],s] }
    end

    # Land troops whose region holds no known enemy are out of the war:
    # an earlier landing, or an enemy destroyed there. Bring them back.
    def stranded?(u)
      u && World::TROOPS[u[1]]&.last==:land && !World::WORKERS.include?(u[1]) && !@enemy.empty? &&
        @chart.travelled(:land,u[2]).keys.none? { |s| @enemy.key?(s) }
    end

    def collect_stranded(ship,army,reserved,sky)
      id,_,at=ship
      waiting=army.select { |u| !reserved[u[0]] && field_unit?(u) && sky.key?(u[2]) && stranded?(u) }
      return false if waiting.empty?
      pickup=waiting.map { |u| u[2] }.uniq.min_by { |s| [s==at ? 0 : 1,sky[s],s] }
      unless pickup==at
        @seat.order(:move,[id],pickup) unless ship[5]==[:move,pickup]
        return true
      end
      room=World::TRANSPORT.fetch(ship[1])
      troops=waiting.select { |u| u[2]==at }.sort_by(&:first).select do |u|
        vol=World::VOLUME.fetch(u[1]); next if vol>room
        room-=vol; true
      end
      troops.each { |u| reserved[u[0]]=true } if troops.any? && @seat.order(:embark,troops.map(&:first),id)==:ok
      true
    end

    def ferry(boats,units,army,home,island,tick,exhausted)
      reserved={}
      boats.each do |ship|
        next if @strategy>=14 && ship[5]&.first==:unload
        id,_,at=ship
        @ports[id] ||= at
        water=@chart.travelled(:water,at)
        cargo=units.select { |u| u[5]==[:aboard,id] }
        loading=units.select { |u| u[5]==[:embark,id] }
        loading.each { |u| reserved[u[0]]=true }
        if cargo.empty?
          next unless loading.empty?
          port=@ports.fetch(id)
          unless @chart.adjacent(port).any? { |land| island.key?(land) && @chart.low_shore?(land) }
            # The shipyard itself may stand above a cliff. Steer to a
            # landing on the home island, not necessarily the launch square.
            port=water.keys.select { |sea| @chart.wet[sea] && @chart.adjacent(sea).any? { |land| island.key?(land) && @chart.low_shore?(land) } }.
              min_by { |sea| [water[sea],distance(sea,home),sea] }
            next unless port
            @ports[id]=port
          end
          if at!=port
            @seat.order(:move,[id],port) unless ship[5]==[:move,port]
            next
          end
          slots=World::TRANSPORT.fetch(:boat)
          # When the home mines are spent there is no point waiting for
          # an unaffordable third soldier. Keep one builder in the town.
          pioneers=exhausted && !@pace ? units.select { |u| World::WORKERS.include?(u[1]) }.drop(1) : []
          batch=(army|pioneers).select do |u|
            next unless World::TROOPS[u[1]].last==:land && island.key?(u[2]) && !reserved[u[0]] && !%i[aboard embark].include?(u[5]&.first)
            vol=World::VOLUME.fetch(u[1])
            next if vol>slots
            slots-=vol
            true
          end
          if batch.size>=(exhausted ? 1 : (@pace && @level==:easy ? 2 : 3))
            shores=@chart.adjacent(at).select { |land| island.key?(land) && @chart.low_shore?(land) }
            next if shores.empty?
            ready,walking=batch.partition { |u| shores.include?(u[2]) }
            walking.group_by { |u| shores.min_by { |land| [distance(u[2],land),land] } }.each do |land,squad|
              march(squad,land,tick)
            end
            # Do not sail off after one scout while the rest is walking.
            if walking.any? || @seat.order(:embark,ready.map(&:first),id)==:ok
              batch.each { |u| reserved[u[0]]=true }
            end
          end
          next
        end
        next unless loading.empty?
        beaches=water.keys.flat_map do |sea|
          next [] unless @chart.wet[sea]
          @chart.adjacent(sea).filter_map do |land|
            next if island.key?(land) || !@chart.low_shore?(land)
            shores=@chart.travelled(:land,land)
            next unless shores.any? { |s,_| @enemy.key?(s) } || !@landed.key?(land)
            [shores.keys.any? { |s| @enemy[s]&.[](1) } ? 0 : (@landed.key?(land) ? 2 : 1),water[sea],-shores.size,land,sea]
          end
        end
        # An unidentified beach is a scouting opportunity, not a reason
        # to abandon eight soldiers there. The loaded ship keeps searching
        # until it identifies a base, or has exhausted the coast it can see.
        frontier=@chart.frontier(water,:water).reject { |s| s==at || @bad_goals[[:water,at,s]] }
        landing=beaches.min
        if landing && (landing.first.zero? || frontier.empty?)
          _,_,_,land,destination=landing
          if destination==at
            @landed[land]=true if @seat.order(:unload,[id],land)==:ok
          elsif ship[5]!=[:move,destination]
            @seat.order(:move,[id],destination)
          end
          next
        end
        next if ship[5]&.first==:move && ship[5][1]!=at
        goal=GameRoomRandom.shuffle(frontier, random: @rng).min_by { |s| [@chart.age(s)<0 ? 0 : 1,water[s],-distance(s,home)] }
        @bad_goals[[:water,at,goal]]=tick+160 if goal && @seat.order(:move,[id],goal)==:route
      end
      reserved
    end
    def distance(a,b)
      ((a % @seat.width)-(b % @seat.width)).abs + ((a / @seat.width)-(b / @seat.width)).abs
    end
  end
end
