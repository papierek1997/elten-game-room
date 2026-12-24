# frozen_string_literal: true
require_relative 'world'
require_relative 'fleet_controls'

module GameRoomPowerEmpires
  # No client-side authority. Exploring or opening a menu only reads the
  # seat's view. Each action is rebuilt from the current selection before
  # sending; a closed or outdated menu cannot order somebody else's unit.
  class Controls
    include FleetControls
    attr_reader :sector,:confirmed_orders
    attr_accessor :aim, :object
    EXIT_BUILDINGS=%i[earthwork wall gate].freeze
    # clientgame.units(sort=True) orders by the original short title's
    # message numbers and unit number, not translated/internal identifiers.
    TITLE_KEYS={
      hall:[82],keep:[4220],castle:[4221],barracks:[99],workshop:[4226],tower:[4228],
      rune_circle:[4299],temple:[4298],crypt:[4304],shipyard:[4357],lair:[4227],great_hall:[7002],orc_barracks:[7001],
      farm:[83],pig_farm:[7000],forge:[4213],mill:[148],stables:[4222],guard:[4276],
      watchpost:[4275],wall:[4331],gate:[4332],massive_gate:[4339],cannon_tower:[4277],worker:[85],
      peon:[7003],grunt:[7004],infantry:[86],archer:[87],rider:[4225],catapult:[4201],
      air_transport:[4230],gunship:[110,4230],dragon:[4231],mage:[4229],priest:[4297],necromancer:[4303],
      boat:[4358],destroyer:[4359],battleship:[4360],submarine:[4361],dark_archer:[4283],zombie:[4295],
      skeleton:[4296],stone_golem:[9000]
    }.transform_values(&:freeze).freeze
    ORDER_INDEX={move:1,position:1,advance:1,waypoint:1,fold_wings:1.5,spread_wings:1.5,patrol:2,work:3,embark:3,load:3,load_all:3,unload_here:3,unload:3,deliver:3,shuttle:3.05,
      surface:1.5,submerge:1.5,deck_mode:3.1,deck_crew:3.2,deck_assign:3.2,cast:4,deck_cast:4.1,build:5,repair:6,resume_build:6,train_once:7,research:8,pause_research:8.1,resume_research:8.1,refit:9,upgrade:9,auto_gather:9.4,
      auto_repair:9.5,pause_upgrade:9.1,resume_upgrade:9.1,mode_offensive:10,mode_defensive:10,cancel_training:10,cancel_job:10,
      rally:11,stop:12,train:13,stop_training:13,repair_all:13}.freeze
    def initialize(seat)
      @seat = seat
      @sector = seat.roster.first&.[](2) || 0
      @ids, @groups = [], {}
      @numbers,@serial={},Hash.new(0)
    end

    def goto(sector)
      return false unless sector.is_a?(Integer) && sector.between?(0,@seat.width*@seat.height-1)
      @object=nil if @sector!=sector
      @sector = sector
      true
    end

    def move(dx,dy,stride:1)
      return false unless [1,5].include?(stride) && dx.abs+dy.abs == 1
      x = (@sector % @seat.width + dx*stride).clamp(0,@seat.width-1)
      y = (@sector / @seat.width + dy*stride).clamp(0,@seat.height-1)
      old = @sector
      goto(y*@seat.width+x)
      old != @sector
    end
    def inspect_sector; @seat.survey(@sector); end
    def economy; @seat.summary; end
    def selection
      return [] if @ids.empty?
      live=@seat.roster.to_h { |r| [r[0],r] }
      @ids.filter_map { |id| r=live[id]; r if r && r[5]&.first!=:aboard }
    end
    def local_units
      @seat.roster.select { |r| r[2]==@sector && World::TROOPS.key?(r[1]) && r[5]&.first!=:aboard }
    end
    def select_one(id)
      return false unless local_units.any? { |r| r[0]==id }
      @ids=[id]
      true
    end

    def available
      @seat.roster.reject { |r| r[5]&.first==:aboard }
    end
    def self.research_taken?(tech,kind)
      tech[:known].include?(kind) || Array(tech[:ordered_research]).include?(kind) ||
        tech[:researching].any? { |_,job| job.first==kind }
    end
    def dragon_stage(id)
      (@seat.automation_flags(id)&.[](5) if @seat.respond_to?(:automation_flags)) || 0
    end
    def tower_status(row)
      return unless TowerAssembly::LIMIT.key?(row[1]) || TowerAssembly::WORK.key?(row[1])
      data=@seat.automation_flags(row[0])&.[](4) if @seat.respond_to?(:automation_flags)
      data if data.is_a?(Array)
    end
    # Soldiers need an open deck now. The vessel's own orders may also wait
    # in its queue until it has surfaced.
    def post_capacity(row,planned:false)
      if row[1]==:submarine
        status=@seat.fleet_status(row[0]) if @seat.respond_to?(:fleet_status)
        return unless planned ? FleetProjection.deck_open?(status) : status&.[](:depth)==:surfaced
      end
      if (state=tower_status(row))
        return if TowerAssembly::WORK.key?(row[1])
        count=state[0]+state[1]
        return count*TowerAssembly::POSTS if count.positive?
      end
      World::TRANSPORT[row[1]]
    end
    def maximum_health(row)
      return DragonGrowth::STAGES.fetch(dragon_stage(row[0])).health if row[1]==:dragon
      status=@seat.fleet_status(row[0]) if FleetRules::HULL.key?(row[1]) && @seat.respond_to?(:fleet_status)
      maximum=FleetRules.maximum_health(row[1],status && status[:equipment])
      towers=tower_status(row)
      maximum+=towers[0]*World::BUILDINGS[:guard][3]+towers[1]*World::BUILDINGS[:cannon_tower][3] if towers
      maximum
    end
    def grounded_dragon?(kind,id)
      kind==:dragon && @seat.respond_to?(:automation_flags) && @seat.automation_flags(id)&.[](4)==true
    end

    def repair_target?(row)
      !row[4] && row[5]&.first!=:aboard &&
        (World::BUILDINGS.key?(row[1]) || @seat.tree.property(row[1],'is_repairable','0')=='1') &&
        row[3]<maximum_health(row)
    end
    def number(row)
      n=@seat.unit_number(row[0]) if @seat.respond_to?(:unit_number)
      return n if n
      @numbers[row[0]] ||= (@serial[row[1]]+=1)
    end
    def directory
      rows=available
      rows.each { |r| number(r) }
      rows.group_by { |r| r[1] }
    end
    def directory_select(ids)
      live=available.to_h { |r| [r[0],true] }
      kept=ids.uniq.select { |id| live[id] }
      return false if kept.empty?
      @ids=kept
      true
    end
    def focus_selection
      row=selection.min_by { |r| [distance(@sector,r[2]),r[0]] }
      row && goto(row[2])
    end
    def clear; @ids=[]; end
    # Personal navigation, never transmitted. Rebind to a fresh private seat
    # after transfer; a lost unit cannot become another player's selection.
    def navigation
      [@sector,@ids.dup,@groups.transform_values(&:dup),@numbers.dup,@serial.dup]
    end
    def resume_navigation(context)
      sector,ids,groups,numbers,serial=context
      live=available.to_h { |r| [r[0],true] }
      goto(sector)
      if @seat.respond_to?(:roster_complete?) && !@seat.roster_complete?
        # Selection and groups can point to the next roster page. Actual
        # commands always reselect from the currently confirmed private rows.
        @ids,@groups,@numbers,@serial=ids.dup,groups.transform_values(&:dup),numbers.dup,serial
        return
      end
      @ids=ids.select { |id| live[id] }
      @groups=groups.transform_values { |group| group.select { |id| live[id] } }
      @numbers=numbers.select { |id,_| live[id] }
      @serial=serial
    end
    def saved_slots
      sync_groups
      live=available.to_h { |r| [r[0],true] }
      @groups.keys.select { |n| @groups[n].any? { |id| live[id] } }.sort
    end

    # Original SoundRTS keyboard families, after applying our unit aliases.
    VEHICLES=%i[boat destroyer battleship submarine air_transport gunship].freeze
    FAMILIES=[%i[infantry grunt zombie stone_golem],%i[archer dark_archer skeleton],%i[rider],
      %i[catapult],%i[dragon],%i[mage priest necromancer],VEHICLES].map(&:freeze).freeze
    def keyboard_selection(kind,step:1,local:false,all:false,subgroup:0,&within)
      tech=@seat.technologies if [:unit,:idle_building].include?(kind)
      rows=available.select do |r|
        next false if local && r[2]!=@sector
        next false if local && within && !within.call(r)
        case kind
        when :workers then World::WORKERS.include?(r[1])
        when :idle then World::WORKERS.include?(r[1]) && !r[5]
        when :idle_catapults then r[1]==:catapult && !r[5]
        when :vehicle_group then VEHICLES.include?(r[1])
        when :troops then World::TROOPS.key?(r[1]) && !World::WORKERS.include?(r[1])
        when :mobile then World::TROOPS.key?(r[1])
        when :unit then !r[4] && (World::TROOPS.key?(r[1]) || offers_building_order?(r,tech))
        when :idle_building
          next false unless World::BUILDINGS.key?(r[1]) && !r[4] && !r[5] && offers_building_order?(r,tech)
          !tech[:researching].key?(r[0])
        else FAMILIES.fetch(kind).include?(r[1])
        end
      end
      return false if rows.empty?
      rows.sort_by! { |r| [TITLE_KEYS.fetch(r[1],[]),number(r)] }
      return select_vehicle_group(rows,local ? @sector : :global) if kind==:vehicle_group
      if all && subgroup.positive?
        # Rebuild from the current roster. Index zero is always the full
        # family, including when a type is lost or a dragon matures.
        groups=if rows.first[1]==:dragon
          rows.group_by { |row| dragon_stage(row[0]) }.sort.reverse.map(&:last)
        else
          rows.group_by { |row| row[1] }.values
        end
        index=subgroup%(groups.size+1)
        rows=groups[index-1] if index.positive?
      end
      unless all
        old=rows.index { |r| r[0]==@ids.first }
        row=if old then rows[(old+step)%rows.size]
          else step<0 ? rows.last : rows.first end
        rows=[row]
      end
      directory_select(rows.map(&:first))
    end
    # Follow the same order as P. Expand a single vehicle or change scope
    # before advancing. Other selections replace @ids and end this cycle.
    private def select_vehicle_group(rows,scope)
      groups=rows.group_by { |row| row[1] }
      types=selection.map { |row| row[1] }.uniq
      index=types.one? && groups.keys.index(types.first)
      if index && @vehicle_selection.equal?(@ids) && @vehicle_scope==scope
        index=(index+1)%groups.size
      end
      @ids=groups.values[index || 0].map(&:first)
      @vehicle_selection,@vehicle_scope=@ids,scope
      true
    end
    def portion(divisor,global:false,&within)
      selected=selection
      return false if selected.empty?
      first=selected.first
      types=selected.map { |r| r[1] }.uniq
      matches=available.select { |r| types.include?(r[1]) && (global || (within ? within.call(r) : r[2]==first[2])) }
      ids=matches.group_by { |r| r[1] }.values.flat_map { |group| group.first(group.size/divisor).map(&:first) }
      unless ids.include?(first[0])
        ids.pop
        ids<<first[0]
      end
      directory_select(ids)
    end

    def building_rows
      tech=@seat.technologies
      available.select { |r| World::BUILDINGS.key?(r[1]) && !r[4] && offers_building_order?(r,tech) }.
        sort_by { |r| [TITLE_KEYS.fetch(r[1],[]),r[0]] }
    end
    def select(group,step:1)
      rows = @seat.roster.reject { |r| r[5]&.first == :aboard }
      tech=@seat.technologies if group==:buildings
      rows.select! do |row|
        _,kind,_,_,site,_=row
        case group
        when :worker,:idle then World::WORKERS.include?(kind)
        when :buildings then World::BUILDINGS.key?(kind) && !site && offers_building_order?(row,tech)
        when :all_buildings then World::BUILDINGS.key?(kind) && !site
        when :forces then World::TROOPS.key?(kind) && !World::WORKERS.include?(kind)
        else false
        end
      end
      rows.select! { |r| r[5].nil? } if group == :idle
      return [] if rows.empty?
      sets = [:buildings,:all_buildings,:idle].include?(group) ? rows.map { |r| [r] } : rows.group_by { |r| r[2] }.values
      # Stable cycling independent of intervening ticks or new trainees.
      sets.sort_by! { |set| [TITLE_KEYS.fetch(set.first[1],[]),set.first[0]] }
      previous = sets.index { |set| set.any? { |r| r[0]==@ids.first } }
      choice = previous ? sets[(previous+step)%sets.size] : (step<0 ? sets.last : sets.first)
      @ids = choice.map(&:first)
      @ids.dup
    end

    def group(slot,remember: false,append: false)
      return [] unless slot.is_a?(Integer) && slot.between?(1,9)
      sync_groups
      if remember || append
        ids = selection.map(&:first)
        return [] if ids.empty?
        return [] unless [:ok,:queued].include?(submit_chunks(:formation,ids,[slot,append ? 1 : 0]))
        @groups.each { |n,old| @groups[n]=old-ids if n!=slot }
        if append && @groups[slot]
          kept=@groups[slot].to_h { |id| [id,true] }
          ids=(available.filter_map { |r| r[0] if kept[r[0]] } | ids)
        end
        @groups[slot]=ids
        return ids.dup
      end
      return @ids.dup if directory_select(@groups.fetch(slot,[]))
      clear
    end

    # [order, argument, recipients]. The view formats these descriptors in
    # the interface language. A single worker lays a foundation; the rest
    # may be assigned to help explicitly. One choice starts continuous work.
    def actions
      return [] if @seat.summary[:outcome]
      roster=@seat.roster
      selected=@ids.to_h { |id| [id,true] }
      rows=roster.select { |r| selected[r[0]] && r[5]&.first!=:aboard }
      return [] if rows.empty?
      tech=@seat.technologies
      place=inspect_sector
      # Like clientgame.orders/send_order: union of individual menus, and
      # only units actually offering a command receive it. Share work for
      # troops with identical capabilities instead of rescanning an army.
      local=roster.select { |r| r[2]==@sector }
      cargo=roster.select { |r| r[5]&.first==:aboard }.group_by { |r| r[5][1] }
      carrier_kinds=roster.to_h { |r| [r[0],r[1]] }
      # A ship and its passengers are on opposite sides of the same shore.
      # Use the inspected shore list, without moving the remote subscription.
      shores=place[:ground] ? Array(place[:shores]) : []
      ships=roster.select do |r|
        (r[2]==@sector || (shores.include?(r[2]) && World::TROOPS[r[1]]&.last==:water)) &&
          !r[4] && post_capacity(r)
      end
      context={local:local,ships:ships,
        cargo:cargo,occupied:cargo.to_h { |id,group| [id,group.sum { |r| MagicRules.passenger_volume(carrier_kinds[id],r[1]) }] }}
      groups=rows.group_by do |r|
        id,k,s,_,site,job=r
        if site || job&.first==:upgrade
          [k,site ? :construction : :upgrading]
        elsif World::BUILDINGS.key?(k) || World::TRANSPORT.key?(k) || FleetRules::HULL.key?(k)
          id
        else
          [k,s,job,@seat.respond_to?(:automation_flags) && @seat.automation_flags(id)]
        end
      end
      merged={}
      groups.each_value do |group|
        unit_actions(group,tech,place,context).each do |cmd,arg,recipients|
          (merged[[cmd,arg]] ||= []).concat(recipients)
        end
      end
      append_deck_mode(merged,rows)
      merged.map { |(cmd,arg),recipients|
        recipients=recipients.uniq
        recipients.sort_by! { |id| carrier_kinds[id]==:rune_circle ? 0 : 1 } if cmd==:load_all
        [cmd,arg,recipients]
      }.
        each_with_index.sort_by { |(op,_,_),i| [ORDER_INDEX.fetch(op,9.8),i] }.map!(&:first)
    end

    private def unit_actions(rows,tech,place,context)
      ids = rows.map(&:first)
      options = fleet_orders(rows,tech,context)
      return [[:cancel_job,:construction,ids]] if rows.first[4]
      if rows.first[5]&.first==:upgrade
        return (World::BUILDINGS.key?(rows.first[1]) ? [[:pause_upgrade,nil,ids]] : [])+[[:cancel_job,:upgrade,ids]]
      end
      obj=@object && @object[0]==@sector ? @object[1] : nil
      flags=[@seat.automation_flags(ids.first)].compact if @seat.respond_to?(:automation_flags)
      if rows.all? { |u| World::TROOPS.key?(u[1]) }
        options << (@aim ? [:position,[@sector,@aim],ids] : [:move,@sector,ids])
        grounded=rows.first[1]==:dragon && flags&.first&.[](4)
        if rows.first[1]==:dragon && !%i[fold_wings spread_wings].include?(rows.first[5]&.first)
          options << [grounded ? :spread_wings : :fold_wings,nil,ids]
        end
        options << [:search,nil,ids]
        options << [:repeat_search,!flags&.first&.[](3),ids]
        if rows.all? { |u| !u[5] || %i[move advance].include?(u[5][0]) } &&
            rows.any? { |u| (u[5]&.[](3) || u[5]&.[](1) || u[2])!=@sector }
          options << [:waypoint,@sector,ids]
        end
        options << [:advance,@sector,ids] if rows.all? { |u| World::TROOPS[u[1]][1].positive? }
        options << [:patrol,@sector,ids] if rows.any? { |u| u[2]!=@sector } && rows.all? { |u| World::TROOPS[u[1]][1].positive? }
        options << [:stop,nil,ids] if rows.any? { |u| u[5] }
        if rows.all? { |r| World::TROOPS[r[1]][1].positive? }
          options<<[:mode_defensive,nil,ids] unless flags && !flags.empty? && flags.all? { |f| f[2]==:defensive }
          options<<[:mode_offensive,nil,ids] unless flags && !flags.empty? && flags.all? { |f| f[2]==:offensive }
          Array(place[:exits]).each { |to,_,open| options<<[:block,[@sector,to],ids] if open && (grounded || rows.all? { |r| World::TROOPS[r[1]].last==:land }) }
        end
        add_engagement_orders(options,rows,ids,place,context,obj) if rows.all? { |r| World::TROOPS[r[1]][1].positive? }
        add_worker_orders(options, rows, ids, place, context, obj, flags)
        add_unit_spells(options,rows,tech,place,context,obj,ids)
        if rows.all? { |r| World::TROOPS[r[1]][5] == :land }
          context[:ships].each do |ship|
            next if ship[2]!=@sector && rows.first[2]!=@sector
            occupied=context[:occupied].fetch(ship[0],0)
            options<<[:embark,ship[0],ids] if rows.any? { |r| MagicRules.accepts?(ship[1],r[1]) && occupied+MagicRules.passenger_volume(ship[1],r[1])<=post_capacity(ship) }
          end
        end
      elsif rows.size == 1
        factory=add_single_unit_orders(options,rows,ids,tech,place,context,obj)
      end
      options.concat(transport_orders(rows,place,context,obj))
      filter_worker_combat_orders(options,rows,flags)
      if !rows.first[5] && !tech[:researching].key?(ids.first) && !(factory && (factory[:repeat] || factory[:training] || factory[:queued].to_i>0))
        (tech[:upgrades][rows.first[1]] || []).each { |k| options << [:upgrade,k,ids] }
      end
      options
    end

    # Hold, siege and focus-fire orders for a selection that can fight.
    private def add_engagement_orders(options,rows,ids,place,context,obj)
      options << [:hold,nil,ids] unless rows.all? { |r| r[5]&.first==:hold }
      if rows.first[1]==:catapult && place[:visibility]==:visible && @seat.respond_to?(:objects)
        targets=context[:siege_targets] ||= @seat.objects(@sector).select do |r|
          r[0]==0 && World::BUILDINGS.key?(r[3]) && !@seat.allied?(r[2])
        end
        building=obj&.first==:entity ? targets.find { |r| r[1]==obj[1] } : nil
        building ||= targets.first if targets.one?
        options << [:siege,[@sector,building[3],building[1]],ids] if building
      end
      # Reading another sector through RemoteSeat#survey would move
      # the subscription away from the target. Use disclosed geography.
      _,kind,origin=rows.first
      under=if FleetRules::SHIPS.include?(kind)
        locations=context[:origins]||={@sector=>place}
        info=locations[origin] ||= @seat.respond_to?(:navigation_survey) ? @seat.navigation_survey(origin) : @seat.survey(origin)
        info[:terrain]==:bridge
      end
      layer=Combat.bridge_filter(kind,kind,under)
      (place[:counts] || {}).keys.filter_map { |owner,type| type unless @seat.allied?(owner) }.uniq.each do |type|
        if World::TROOPS[type]&.last==:air && rows.any? { |r| !TechTree.for.list(r[1],'target_types').include?('air') }
          next unless type==:dragon && @seat.respond_to?(:objects)
          grounded_targets=context[:grounded_targets] ||= @seat.objects(@sector).select { |r|
            r[0]==0 && r[3]==:dragon && r[10] && !@seat.allied?(r[2]) }
          next if grounded_targets.empty?
          if obj && obj[0]==:entity && obj[3]==type && !@seat.allied?(obj[2])
            next unless grounded_targets.any? { |r| r[1]==obj[1] }
          end
        end
        next if Combat.bridge_blocks?(layer,type,place[:terrain]==:bridge)
        options << [:focus_fire,obj && obj[0]==:entity && obj[3]==type && !@seat.allied?(obj[2]) ? [@sector,type,obj[1]] : [@sector,type],ids]
      end
    end

    # Tower attachment, upgrade, research and training orders for one
    # selected building or unit. Returns its factory for the caller.
    private def add_single_unit_orders(options,rows,ids,tech,place,context,obj)
      id,kind = rows.first
      if (limit=TowerAssembly::LIMIT[kind]) && @ids.one?
        state=tower_status(rows.first)
        if state && state[2]
          options<<[:cancel_attachment,nil,ids]
        elsif !state || state[0]+state[1]<limit
          @seat.roster.each do |tower|
            next unless tower[2]==rows.first[2] && TowerAssembly::WORK.key?(tower[1]) &&
              !tower[4] && !tower[5] && !tower_status(tower) && !context[:cargo].key?(tower[0])
            options<<[:attach_tower,tower[0],ids]
          end
        end
      end
      factory=@seat.respond_to?(:order_factory) ? @seat.order_factory(id) : @seat.factory(id)
      if factory && factory[:paused_upgrade]
        options<<[:resume_upgrade,nil,ids] unless factory[:upgrade_resuming]
        options<<[:cancel_job,:upgrade,ids]
      end
      options.concat(building_research_orders(id,kind,tech,factory))
      if factory && Training::BUILDINGS.key?(kind)
        options << [:rally,@sector,ids]
        Array(place[:deposits]).each_with_index { |q,i| options<<[:rally,obj && obj[0]==:node && obj[1]==i ? [@sector,i,obj[2]] : [@sector,i],ids] if q.positive? && @seat.tree&.list(kind,'can_train')&.any? { |k| World::WORKERS.include?(k) } }
        (Training::BUILDINGS.fetch(kind) & (@seat.tree&.list(kind,'can_train') || [])).each do |unit|
          next unless @seat.can_train?(unit)
          options << [:train_once,unit,ids]
          options << [:train,unit,ids] if unit != factory[:repeat]
        end
        options << [:stop_training,nil,ids] if factory[:repeat]
        options << [:cancel_training,nil,ids] if !factory[:cancel_research] && (factory[:training] || factory[:queued].to_i>0)
      end
      factory
    end

    private def add_unit_spells(options,rows,tech,place,context,obj,ids)
      return if tech[:spells].empty?
      kind = rows.first[1]
      tech[:spells].each do |spell|
        next unless kind==Development::MAGIC.fetch(spell).first
        if spell==:raise_dead
          options << [:cast,[spell,@sector,@aim || Terrain::CENTER],ids]
        elsif Development::SELF_SPELLS.include?(spell)
          options << [:cast,[spell],ids]
        elsif spell==:conversion
          (place[:counts] || {}).keys.filter_map { |owner,type| type if type!=:rune_circle && !@seat.allied?(owner) &&
            (World::TROOPS.key?(type) || World::BUILDINGS.key?(type)) }.uniq.each { |type| options << [:cast,obj && obj[0]==:entity && obj[3]==type && !@seat.allied?(obj[2]) ? [spell,@sector,type,obj[1]] : [spell,@sector,type],ids] }
        elsif spell==:recall && obj && %i[own entity].include?(obj[0]) &&
            (transport=@seat.roster.find { |r| r[0]==obj[1] }) && World::TROOPS.key?(transport[1]) &&
            World::TRANSPORT.key?(transport[1]) && context[:cargo][transport[0]]&.any?
          options << [:cast,[spell,transport[2],transport[1],transport[0]],ids]
        else
          options << [:cast,(@aim ? [spell,@sector,@aim] : [spell,@sector]),ids]
        end
      end
    end

    private def filter_worker_combat_orders(options,rows,flags)
      if rows.all? { |r| World::WORKERS.include?(r[1]) } &&
          !(flags && !flags.empty? && flags.all? { |f| f[2]==:offensive })
        options.reject! { |op,_,_| %i[advance patrol focus_fire block hold search].include?(op) }
      end
    end

    private def transport_orders(rows,place,context,obj)
      ids=rows.map(&:first)
      options=[]
      if rows.one? && (capacity=post_capacity(rows.first,planned:true))
        cargo=context[:cargo][ids.first]
        free=capacity-context[:occupied].fetch(ids.first,0)
        reachable=case World::TROOPS[rows.first[1]]&.last
          when :air then place[:ground]
          when :water
            if rows.first[1]==:submarine
              place[:ground] && Array(place[:shores]).include?(rows.first[2])
            else
              place[:ground] && !place[:high] && distance(rows.first[2],@sector)==1
            end
          else rows.first[2]==@sector end
        if reachable
          options<<[:load_all,@sector,ids] if free.positive?
          if obj && obj.first==:own && (passenger=context[:local].find { |r| r[0]==obj[1] }) && World::TROOPS[passenger[1]]&.last==:land && MagicRules.accepts?(rows.first[1],passenger[1]) && MagicRules.passenger_volume(rows.first[1],passenger[1])<=free
            options<<[:load,passenger.first,ids]
          end
        end
        if cargo && World::TROOPS.key?(rows.first[1])
          options<<[:unload_here,nil,ids]
          if place[:ground] && (World::TROOPS.fetch(rows.first[1]).last!=:water || !place[:high])
            options<<[:unload,@sector,ids]
            options<<[:deliver,@sector,ids]
            # Workers aboard can shuttle loads from this deposit to a store.
            if cargo.any? { |r| World::WORKERS.include?(r[1]) }
              Array(place[:deposits]).each_with_index { |q,i| options<<[:shuttle,[@sector,i],ids] if q.to_i.positive? }
            end
          end
        end
        # A building releases its own guard locally; the inspected square
        # is only a destination for mobile transports, never for a tower.
        options<<[:unload,rows.first[2],ids] if cargo && World::BUILDINGS.key?(rows.first[1])
      end
      options
    end

    # Each garrison acts in its own sector. Nil is never a mobile destination.
    def garrison_actions
      rows=selection.reject { |r| r[4] || r[5]&.first==:upgrade }
      passengers=@seat.roster.select { |r| r[5]&.first==:aboard }.group_by { |r| r[5][1] }
      fill=[]
      empty=[]
      rows.each do |row|
        id,kind=row
        next unless World::BUILDINGS.key?(kind) && (capacity=post_capacity(row))
        riders=passengers.fetch(id,[])
        fill<<id if riders.sum { |r| MagicRules.passenger_volume(kind,r[1]) }<capacity
        empty<<id unless riders.empty?
      end
      [[:load_all,nil,fill],[:unload,nil,empty]].reject { |c| c.last.empty? }
    end

    def execute(choice,flags:0)
      options=choice[1].nil? && %i[load_all unload].include?(choice[0]) ? garrison_actions : actions
      current = options.find { |op| op == choice }
      return :unavailable unless current
      command, argument, ids = current
      # Stopping/cancelling is immediate in SoundRTS, irrespective of the
      # Enter modifiers. A waypoint already appends to the existing move.
      if flags!=0 && !%i[stop stop_training cancel_training cancel_job auto_gather auto_repair mode_offensive mode_defensive waypoint].include?(command)
        return :unavailable unless OrderQueue::MODIFIABLE.include?(command)
        command,argument=:modified,[command,argument,flags]
      end
      result=submit_order(command,ids,argument)
      # A selected meadow belongs to this project only. This also covers
      # queued jobs and remote orders before their foundations appear.
      if current.first==:build && @object && @object.last.first==:plot &&
          !EXIT_BUILDINGS.include?(current[1].first) && %i[ok queued site].include?(result)
        @object=nil
      end
      result
    end

    def default_order(descriptor)
      ids=selection.map(&:first)
      ids.empty? ? :selection : submit_order(:contextual,ids,descriptor)
    end

    private
    def add_worker_orders(options, rows, ids, place, context, obj, flags)
      if rows.all? { |u| World::WORKERS.include?(u[1]) }
        options << [:repair_all,nil,ids] unless rows.all? { |r| r[5]&.first==:repair_all }
        [:auto_gather,:auto_repair].each_with_index do |op,i|
          unless flags.nil? || flags.empty?
            options<<[op,true,ids] unless flags.all? { |f| f[i] }
            options<<[op,false,ids] unless flags.none? { |f| f[i] }
          end
        end
        place[:deposits]&.each_with_index { |stock,i| options << [:work,obj && obj[0]==:node && obj[1]==i ? [@sector,i,obj[2]] : [@sector,i],ids] if stock.positive? }
        if place[:visibility] == :visible
          options << [:tend,@sector,ids] unless rows.all? { |r| r[5]==[:tend,@sector] }
          (context[:build] ||= @seat.build_choices(@sector)).each do |kind|
            next unless @seat.tree.list(rows.first[1],'can_build').include?(kind)
            if EXIT_BUILDINGS.include?(kind)
              Array(place[:wall_exits]).each { |dst| options << [:build,[kind,@sector,dst],ids] }
            else
              target=[kind,@sector]
              target<<obj[1] if obj && obj[0]==:plot && @seat.tree.property(kind,'is_buildable_anywhere')!='1'
              options << [:build,target,ids]
            end
          end
        end
        if obj && obj[0]==:entity && @seat.allied?(obj[2])
          rec=@seat.objects(@sector).find { |r| r[0]==0 && r[1]==obj[1] }
          options<<[:resume_build,obj[1],ids] if rec && rec[6]==1
          options<<[:repair,obj[1],ids] if rec && rec[5]==1
        end
        context[:local].each do |r|
          options << [:resume_build,r[0],ids] if r[4]
          options << [:repair,r[0],ids] if repair_target?(r)
        end
      end
    end

    def submit_order(command,ids,argument)
      sync_groups
      # SoundRTS removes individually retasked members from a saved group.
      # Determine that once for the complete selection, before wire chunking.
      ordered=ids.to_h { |id| [id,true] }
      split=@groups.values.flat_map { |members| members.size==ordered.size && members.all? { |id| ordered[id] } ? [] : members.select { |id| ordered[id] } }.uniq
      unless split.empty?
        result=submit_chunks(:formation,split,[0,1])
        return result unless [:ok,:queued].include?(result)
        @groups.transform_values! { |members| members-split }
      end
      submit_chunks(command,ids,argument)
    end

    def sync_groups
      current=@seat.saved_groups if @seat.respond_to?(:saved_groups)
      @groups=current.transform_values(&:dup) if current
    end
    def submit_chunks(command,ids,argument)
      @confirmed_orders=[]
      return @seat.order_group(command,ids,argument) if @seat.respond_to?(:order_group)
      if OrderQueue.foundation?(command,argument) || command==:search
        result=@seat.order(command,ids,argument)
        @confirmed_orders=@seat.order_confirmation if result==:ok && @seat.respond_to?(:order_confirmation)
        @confirmed_orders=[[command,argument,ids]] if result==:resources
        return result
      end
      # Independent moves may be divided for the wire, never silently truncate.
      ids.each_slice(64).with_index do |chunk,i|
        result = @seat.order(command,chunk,command==:formation && i>0 ? [argument.first,1] : argument)
        @confirmed_orders.concat(@seat.order_confirmation) if result==:ok && @seat.respond_to?(:order_confirmation)
        if result!=:ok
          @confirmed_orders=[[command,argument,chunk]] if result==:resources && @confirmed_orders.empty?
          # Earlier chunks already obey, exactly as for a remote player.
          return i.positive? ? :partial : result unless command==:upgrade && @confirmed_orders.any? && i.positive?
          break
        end
      end
      if command==:upgrade && ids.size>1
        @confirmed_orders=@confirmed_orders.map { |d| d.dup.tap { |row| row[3]=ids.size } }
      end
      :ok
    end

    private
    def research_options(id,kind,tech)
      tech[:available].select { |t| Development::TECH.fetch(t).first==kind &&
        !Controls.research_taken?(tech,t) }
    end
    # Use the same capabilities as the order list, without changing the
    # remote factory focus or querying every building while cycling with W.
    def offers_building_order?(row,tech)
      id,kind=row
      return true if row[5]&.first==:upgrade
      return true if Training::BUILDINGS.key?(kind) || World::TRANSPORT.key?(kind)
      tech[:researching].key?(id) || !Array(tech[:upgrades][kind]).empty? || !research_options(id,kind,tech).empty?
    end
    def distance(a,b)
      ((a % @seat.width)-(b % @seat.width)).abs + ((a/@seat.width)-(b/@seat.width)).abs
    end
  end
end
