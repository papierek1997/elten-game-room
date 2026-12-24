# frozen_string_literal: true
require_relative '../table_control'
require_relative 'radio'
require_relative 'remote_observation'
require_relative 'practice_view'

module GameRoomPowerEmpires
  # Nonblocking adapter for the *same* Controls/Playfield as a local seat.
  # Its read methods never wait for the network. Only a confirmed receipt
  # from the authority completes an order. At most one order is in flight.
  class RemoteSeat
    include RemoteFleet
    include RemoteObservation
    include RemotePracticeView
    SYMBOLS=(World::TROOPS.keys+World::BUILDINGS.keys+Development::TECH.keys+Development::MAGIC.keys+
      Match::KINDS.values+Terrain::TYPES+%i[packing_siege converting conversion_attempt conversion_started conversion_interrupted construction search_contact search_complete search_blocked aboard board_wait housing wood gold stone prerequisite visible remembered unknown plain lake sea pass
      mountain river path bridge portal teleport ford forest marsh depleted built lost under_attack attack offensive sector_secured sector_defended sector_harassed sector_progress spell melee ranged mixed surrender eliminated defeat no_recovery researched queue_failed no_launch_space unload_blocked return_delivery shuttle dig drop draw default archers magic paused_research paused_upgrade fire panic retreat retrofitted spell_failed]).uniq.to_h { |k| [k.to_s,k] }.freeze
    STATUS=%w[ok paused selection invalid route route_full shore no_target cooldown site prerequisite resources housing finished surface_first submarine_busy
      duplicate gap sequence unavailable sector spell mana busy upgrading transport passengers workers deposit research building known store no_repairs queue_full rune_keeper cannot_land cannot_take_off vehicle_busy no_passengers no_crew].to_h { |v| [v,v.to_sym] }.freeze
    DEFAULT_TECH={known:[].freeze,researching:{}.freeze,ordered_research:[].freeze,available:[].freeze,upgrades:{}.freeze,spells:[].freeze}.freeze
    LOADING={visibility: :loading}.freeze
    LIMIT=64
    attr_reader :width,:height,:roster,:summary,:technologies,:number,:revision,:notice_tick,:public_result
    attr_reader :tree,:sector_metres
    attr_writer :table_paused
    def initialize(radio,clock:-> {Process.clock_gettime(Process::CLOCK_MONOTONIC)})
      @radio,@clock=radio,clock
      @orders,@receipts,@notices=[],[],[]
      @revision=0
      reconnect
    end
    def ready?; @radio.ready && (!@number.nil? || spectating?) && !@summary.nil? && @first_scan; end
    def roster_complete?; @complete_scan; end
    def observer?; @observer==true; end
    def eliminated?; @summary && @summary[:eliminated]==true; end
    def participant_fates; @participant_fates || []; end
    def observation_allies; @observation_allies || []; end
    def observation_target; @observation_target; end
    def set_observation_target(target)
      return false unless observation_allies.include?(target)
      return true if target==@observation_target
      @observation_target=target
      clear_army_queries
      true
    end
    private def clear_army_queries
      @navigation_memory={}
      @roster=[]; @after=@ceiling=0; @sweep={}; @sweep_points={}
      @first_scan=@complete_scan=@observation_target.nil?
      @factories={}; @factory_focus=nil; @points={}; @mana={}; @fleet={}
      @unit_numbers={}; @distances={}; @order_factories={}; @modes={}
      @saved_groups=@group_scan=nil; @groups_fresh=false
      @jobs.delete_if { |key,_| %i[units factory technology ally_units ally_factory ally_technology].include?(key) }
      %i[units factory technology ally_units ally_factory ally_technology].each { |key| @next[key]=0.0 }
      @technologies=DEFAULT_TECH
      @revision+=1
    end
    def defeated?; @side && @summary && @summary[:outcome].is_a?(Integer) && @side!=@summary[:outcome]; end
    def allied?(s); @allies.include?(s); end
    def original_board?; @original; end
    def factory(id)
      return unless @roster.any? { |r| r[0]==id && Production::FACILITIES.include?(r[1]) && !r[4] }
      if @factory_focus!=id
        @factory_focus=id
        @next[eliminated? ? :ally_factory : :factory]=0.0
      end
      @factories[id]
    end
    def can_train?(kind); @train.include?(kind); end
    def order_factory(id); @order_factories[id]; end
    def fleet_status(id); @fleet[id]; end
    def unit_mana(id); @mana[id]; end
    def owned_point(id); @points[id]; end
    def unit_number(id); @unit_numbers[id]; end
    def distance_to_goal(id); @distances[id]; end
    def saved_groups
      @saved_groups if @groups_fresh && @orders.none? { |item| item.first==:formation }
    end
    def objects(s); s==@sector && @seen ? Array(@seen[:objects]) : []; end
    def automation_flags(id); @modes && @modes[id]; end
    def target_point(s,id)
      return unless s==@sector && @seen && @seen[:visibility]==:visible
      case id.first
      when :own then owned_point(id[1])
      when :deposit then @seen[:marks][id[1]]
      when :plots then @seen[:marks].last
      when :entity then objects(s).find { |r| r[0]==0 && r[1]==id[1] }&.[](4)
      when :node,:plot then id.last
      when :army then @seen[:points][[id[1],id[2]]]
      end
    end
    def build_choices(sector); @sector==sector && @seen ? @seen[:build] : []; end
    def can_build?(kind,sector); build_choices(sector).include?(kind); end
    def ambient_sources(at,point=nil)
      if @ear!=point || @listening_at!=at
        moved_sector=@listening_at!=at
        @ear,@listening_at=point,at
        # A moving listener must never restart the map's object pagination.
        @next[spectating? ? :watch : :sector]=0.0 if moved_sector && @sector_page.zero? && !@jobs.key?(spectating? ? :watch : :sector)
      end
      return [] unless @ambient && @ambient_time && @clock.call-@ambient_time<=1.5
      return @ambient if at==@ambient_at
      # While a newer view travels, continue only the terrain already heard
      # nearby. Do not restart a river on each arrow or extrapolate an enemy.
      @ambient.select do |s,code|
        Cues::TERRAIN_VOICES.value?(Cues::AMBIENT[code]) &&
          ((s%@width)-(at%@width)).abs+((s/@width)-(at/@width)).abs<=3
      end
    end
    def survey(s)
      if s!=@sector
        @sector,@seen,@entry=s,nil,nil
        @sector_page=0
        @sector_rows={}
        @next[spectating? ? :watch : :sector]=0.0
      end
      @seen || LOADING
    end
    # Static, already disclosed geography for rapid panning. This never
    # subscribes to another sector or retains enemy objects or wall states.
    def navigation_survey(s)
      return @seen if s==@sector && @seen
      @navigation_memory.fetch(s,{visibility: :unknown})
    end
    # Knowing the sector makeup does not require paging every individual
    # object on it. Orders and Tab still require the detailed snapshot.
    def entry_survey(s)
      complete=survey(s)
      complete.equal?(LOADING) ? (@entry || LOADING) : complete
    end
    def awaiting?
      !@seen || (@factory_focus && !@factories.key?(@factory_focus))
    end
    def find_sector(from,kind,step)
      @landmark=[from,kind,step]
      @found=nil
      @next[:landmark]=0.0
      :pending
    end
    def take_landmark
      result=@found
      @found=nil
      result
    end
    def cancel_landmark
      @landmark=@found=nil
    end
    def take_order_results; @receipts.shift(@receipts.size); end
    def take_receipts; take_order_results.map(&:first); end
    def take_notices; @notices.shift(@notices.size); end
    def order(kind,ids,target=nil); order_group(kind,ids,target); end
    def order_group(kind,ids,target=nil)
      return :paused if @table_paused
      return :unavailable unless !observer? && !eliminated? && ready? && @radio.ready && !@summary[:outcome] && Match::KINDS.key?(kind.to_s)
      return :unavailable unless kind==:resign ? ids.empty? && target.nil? : !ids.empty?
      if OrderQueue.foundation?(kind,target) || kind==:search
        payload=Match.wire_ids(kind,ids,target)
        return :selection unless payload
        chunks=[payload]
      else
        chunks=kind==:resign ? [[]] : ids.each_slice(64).to_a
      end
      return :busy if @orders.size+chunks.size>LIMIT
      unit=@roster.find { |r| r[0]==ids.first }
      group={accepted:0,requested:ids.size,origin:unit && [unit[2],owned_point(unit[0])],details:[],flags:kind==:contextual ? target[1] : (kind==:modified ? target[2] : 0)}
      chunks.each_with_index { |chunk,i| @orders << [kind,chunk,kind==:formation && i>0 ? [target[0],1] : target,group,nil] }
      :queued
    end

    # Called by the existing UI progress driver immediately after Radio#tick.
    def refresh
      if @epoch!=@radio.epoch
        @epoch=@radio.epoch
        reconnect
      end
      return unless @radio.ready
      @now=@clock.call
      @budget=3
      @jobs.keys.each do |type|
        next unless @jobs.key?(type) # A hello reply may invalidate an old ally's pages.
        id,arg=@jobs.fetch(type)
        if @radio.answered?(id)
          data=@radio.take(id)
          @jobs.delete(type)
          apply(type,arg,data)
        elsif !@radio.pending?(id)
          @jobs.delete(type)
          @next[type]=@now+0.12 # retry an uncertain order using the exact same payload/number
        end
      end
      ask(:hello,nil,1.0)
      if observer?
        ask(:watch,[@spectator_perspective,@observation_generation || 0,*sector_query],0.45) if spectating? && @summary
        return
      end
      return unless @summary && !observer?
      if (first=@orders.first) && !@sequence.nil?
        first[4] ||= @sequence+1
        ask(:order,{'cmd'=>first[0].to_s,'ids'=>first[1],'target'=>first[2],'n'=>first[4]},0.0)
      end
      # Alerts must not wait behind repeated roster pages or rapid cursor moves.
      ask(:alerts,nil,0.25)
      ask(:landmark,@landmark,0.0) if @landmark
      query=sector_query
      query=[query[0],query[1],query[2],query[3],true] if practice_view?
      ask(:sector,query,0.45) if @sector
      if eliminated?
        if @observation_target
          ask(:ally_units,[@observation_target,@after,@ceiling],0.04)
          ask(:ally_factory,[@observation_target,@factory_focus],0.7) if @factory_focus
          ask(:ally_technology,[@observation_target],2.0)
        end
        return
      end
      ask(:units,[@after,@ceiling],0.04)
      ask(:factory,@factory_focus,0.7) if @factory_focus
      ask(:technology,nil,2.0)
    end

    private
    def sector_query
      return [@sector,@sector_page] unless @sector_page.zero?
      return [@sector,0,@ear,@listening_at] if @listening_at && @listening_at!=@sector
      @ear ? [@sector,0,@ear] : [@sector,0]
    end
    def reconnect
      @navigation_memory={}
      @jobs,@next={},Hash.new(0.0)
      @number=@summary=@sequence=@seen=@entry=@factory_focus=@observer=nil
      @participant_fates=@observation_allies=[]
      @observation_target=nil
      # A radio epoch changes within this match. Keep the chosen viewpoint,
      # but never its previous map or permission to watch.
      @spectating=@spectator_seats=nil
      @practice_allowed=@practice_view=false
      @observation_generation=0
      @observation_audio=nil
      @side=@public_result=nil
      @tree=nil
      @ambient=nil
      @ear=@listening_at=nil
      cancel_landmark
      @first_scan=@complete_scan=false
      @allies,@train,@roster,@factories=[],[],[],{}
      @order_factories={}
      @fleet={}
      @mana={}
      @unit_numbers={}
      @distances={}
      @saved_groups=@groups_fresh=@group_scan=nil
      @last_group_ack=0
      @modes={}
      @technologies=DEFAULT_TECH
      @after=@ceiling=@sector_page=@notice_tick=0
      @sweep,@sector_rows,@sweep_points,@points={},{},{},{}
      @notices.clear
      @revision+=1
    end
    def ask(type,arg,interval)
      return if @jobs.key?(type) || @budget.zero? || @now<@next[type]
      if (id=@radio.request(type.to_s,arg))
        @watch_sent=@now if type==:watch
        @sector_sent=@now if type==:sector
        @jobs[type]=[id,arg]
        @next[type]=@now+interval
        @budget-=1
      end
    end
    def enum(v); SYMBOLS[v.to_s]; end
    def decode_factory(s)
      {building:enum(s['building']),training:enum(s['training']),repeat:enum(s['repeat']),
        research:enum(s['research']),cancel_research:s['cancel_research']==true,
        paused_research:enum(s['paused_research']),paused_remaining:s['paused_remaining'],resuming:s['resuming']==true,
        paused_upgrade:enum(s['paused_upgrade']),upgrade_remaining:s['upgrade_remaining'],upgrade_resuming:s['upgrade_resuming']==true,
        blocked:enum(s['blocked']),remaining:s['remaining'],rally:s['rally'],queued:s['queued'].to_i,
        queue:Array(s['queue']).first(Production::QUEUE_LIMIT).filter_map { |op,kind|
          action=enum(op);type=enum(kind)
          [action,type] if %i[train research].include?(action) && type
        },recruitment:Array(s['recruitment']).first(Production::QUEUE_LIMIT).filter_map { |kind,count|
          type=enum(kind)
          [type,count] if World::TROOPS.key?(type) && count.is_a?(Integer) && count.between?(1,Production::QUEUE_LIMIT)
        }}
    end
    def numeric_summary(raw)
      keys=%i[gold wood housing in_use reserved sequence tick]
      return unless raw.is_a?(Hash) && keys.all? { |k| raw[k.to_s].is_a?(Integer) && raw[k.to_s]>=0 }
      row=keys.to_h { |k| [k,raw[k.to_s]] }
      row[:stone]=raw['stone'] if raw['stone'].is_a?(Integer) && raw['stone']>=0
      row[:housing_limit]=raw['housing_limit'] if raw['housing_limit'].is_a?(Integer) && raw['housing_limit']>=0
      row[:eliminated]=true if raw['eliminated']==true
      row[:no_recovery]=true if row[:eliminated] && raw['no_recovery']==true
      row[:score]=raw['score'] if raw['score'].is_a?(Array) && raw['score'].size==8 && raw['score'].all? { |n| n.is_a?(Integer) && n>=0 }
      outcome=raw['outcome']
      row[:outcome]=outcome=='draw' ? :draw : (outcome if outcome.is_a?(Integer) && outcome>=0)
      row
    end
    def apply_roster_page(arg, data)
      return unless data.is_a?(Hash) && data['rows'].is_a?(Array) && data['rows'].size<=8 && arg==[@after,@ceiling]
      ceiling=data['ceiling']
      return unless ceiling.is_a?(Integer) && ceiling>=@after && (@ceiling.zero? || @ceiling==ceiling)
      ids=data['rows'].map { |r| r[0] if r.is_a?(Array) && r.size==6 && enum(r[1]) }
      return unless ids.each_with_index.all? { |id,i| id.is_a?(Integer) && id>(i.zero? ? @after : ids[i-1]) && id<=ceiling } && (data['done']==true || !ids.empty?)
      stamp,slots,at=data['groups'] || [0,'0'*data['rows'].size,0]
      if @after.zero?
        @group_scan={}
        @group_stamp=stamp
      end
      @group_scan=nil unless stamp==@group_stamp && at.is_a?(Integer) && at>=@last_group_ack &&
        slots.is_a?(String) && slots.size==data['rows'].size && /\A[0-9]*\z/.match?(slots)
      data['rows'].each_with_index do |r,i|
        action=r[5].is_a?(Array) ? r[5].dup : nil
        action[0]=enum(action[0]) if action
        row=[r[0],enum(r[1]),r[2],r[3],r[4],action]
        @sweep[r[0]]=row
        if @group_scan && (slot=slots.getbyte(i)-48)>0
          (@group_scan[slot]||=[]) << r[0]
        end
        apply_roster_mode(r[0],row[1],Array(data['modes'])[i])
        mana=Array(data['mana'])[i]
        if mana.is_a?(Array) && mana.size==2 && mana.all? { |n| n.is_a?(Integer) && n.between?(0,1_000_000) } && mana[0]<=mana[1]
          @mana[r[0]]=mana.dup
        else
          @mana.delete(r[0])
        end
        point=Array(data['points'])[i]
        n=Array(data['numbers'])[i]
        d=Array(data['dist'])[i]
        d.is_a?(Numeric) && d.finite? && d>=0 ? @distances[r[0]]=d : @distances.delete(r[0])
        @unit_numbers[r[0]]=n if n.is_a?(Integer) && n.positive?
        if point.is_a?(Integer) && point.between?(0,10200)
          @sweep_points[r[0]]=point
          @points[r[0]]=point unless @complete_scan
        end
        @roster << row unless @complete_scan
      end
      unless @complete_scan
        @first_scan=true
        @sector ||= @roster.first&.[](2) || 0
        @revision+=1
      end
      apply_producer_rows(data,ids)
      if data['done']==true
        @complete_scan=true
        if @group_scan && @orders.none? { |item| item.first==:formation }
          @saved_groups=@group_scan
          @groups_fresh=true
        end
        @roster=@sweep.values
        # A sector and its local position belong to the same snapshot.
        # While aboard a transport there is no independent position.
        @points,@sweep_points=@sweep_points,{}
        @sweep={}
        @after=@ceiling=0
        @next[eliminated? ? :ally_units : :units]=@now+1.0
        @sector ||= @roster.first&.[](2) || 0
        @first_scan=true
        @revision+=1
        live=@roster.to_h { |r| [r.first,true] }
        @unit_numbers.keep_if { |id,_| live.key?(id) }
        @distances.keep_if { |id,_| live.key?(id) }
        @modes&.keep_if { |id,_| live.key?(id) }
        @order_factories.keep_if { |id,_| live.key?(id) }
        @fleet.keep_if { |id,_| live.key?(id) }
        @mana.keep_if { |id,_| live.key?(id) }
        @factories.delete_if { |id,_| !live.key?(id) }
        @factory_focus=nil unless live.key?(@factory_focus)
      elsif !data['rows'].empty?
        @after,@ceiling=data['rows'].last.first,data['ceiling']
      end
    end

    # Per-unit flags from a roster page: automation, dragon stage, tower crew.
    def apply_roster_mode(id,kind,mode)
      if mode.is_a?(Array) && [3,4,5,7].include?(mode.size)
        (@modes||={})[id]=[mode[0]==true,mode[1]==true,mode[2]=='defensive' ? :defensive : :offensive,mode[3]==true]
        if kind==:dragon
          stage=DragonGrowth.valid_stage?(mode[5]) ? mode[5] : 0
          @modes[id].push(mode[4]==true,stage,mode[6]==true)
        elsif (TowerAssembly::LIMIT.key?(kind) || TowerAssembly::WORK.key?(kind)) &&
            mode[4].is_a?(Array) && mode[4].size==4
          guard,cannon,progress,crew=mode[4]
          if [guard,cannon].all? { |n| n.is_a?(Integer) && n.between?(0,4) } && guard+cannon<=4 &&
              (progress.nil? || progress.is_a?(Integer) && progress.between?(0,100)) &&
              (crew.nil? || crew.is_a?(Integer) && crew.between?(0,2))
            @modes[id]<<mode[4]
          end
        end
      end
    end

    def apply_sector_page(arg, data)
      return unless data.is_a?(Hash) && data['sector']==@sector && arg[0]==@sector && arg[1]==@sector_page
      visibility=enum(data['visibility'])
      return unless %i[visible remembered unknown].include?(visibility)
      # Live objects and remembered contacts use different lists. A scout
      # may enter or leave between pages; the next page is not a continuation.
      if data['page']==0
        @sector_visibility=visibility
      elsif visibility!=@sector_visibility && @sector_page.positive?
        @sector_page=0
        @seen=@entry=nil
        @seen={visibility:visibility,terrain:enum(data['terrain']),last_contacts:{},counts:{},build:[]} unless visibility==:visible
        @next[spectating? ? :watch : :sector]=0.0
        @revision+=1
        return
      end

      apply_sector_ambience(arg[3] || @sector, data) if data['page'] == 0
      if visibility == :visible
        apply_visible_sector_page(data)
      else
        apply_hidden_sector_page(data, visibility)
      end
    end

    def apply_sector_ambience(origin, data)
      return unless origin == (@listening_at || @sector)

      @ambient_at, @ambient_time = origin, @clock.call
      @ambient = Array(data['ambient']).first(Cues::AMBIENT_LIMIT).select do |row|
        next unless row.is_a?(Array) && row.size == 3
        sector, cue, point = row
        sector.is_a?(Integer) && sector.between?(0, @width * @height - 1) &&
          cue.is_a?(Integer) && cue.between?(0, Cues::AMBIENT.size - 1) &&
          point.is_a?(Integer) && point.between?(0, 10200)
      end
    end

    def apply_hidden_sector_page(data, visibility)
      @remembered = {} if data['page'] == 0 || !@remembered
      Array(data['memory']).first(8).each do |side, kind, count|
        type = enum(kind)
        @remembered[[side, type]] = count if type && count.is_a?(Integer)
      end
      navigation = remembered_navigation_page(data)
      @seen = {
        visibility: visibility, terrain: enum(data['terrain']), high: data['high'] == true,
        last_contacts: @remembered.dup, counts: {}, deposits: nil, build: []
      }.merge(navigation)
      @entry = nil
      page, last = %w[page last].map { |key| data[key].is_a?(Integer) ? data[key] : 0 }
      @sector_page = last > page ? page + 1 : 0
      @next[:sector] = 0.0 if @sector_page > 0
      @revision += 1
      remember_navigation if visibility == :remembered
      nil
    end

    def apply_visible_sector_page(data)
      page, last = data.values_at('page', 'last')
      return unless page.is_a?(Integer) && last.is_a?(Integer) && page.between?(0,last)
      unless page==@sector_page
        return unless page==last && page<@sector_page # the authority clamped a now-absent page
        @sector_page=0
        @sector_rows,@sector_build,@seen,@entry={},[],nil,nil
        @revision+=1
        @next[:sector]=0.0
        return unless page.zero?
      end
      if page.zero?
        @sector_rows={}
        @sector_points={}
        @object_rows=[]
        @marks=Array(data['marks']).first(4).map { |p| p if p.is_a?(Integer) && p.between?(0,10200) }
        @sector_build=Array(data['build']).filter_map { |v| enum(v) }
        @plots=data['plots']
        @water_edges=Array(data['water_edges']).select { |s| s.is_a?(Integer) && s.between?(0,@width*@height-1) }
        @wrap_exits=sector_numbers(data['wrap_exits'])
        @wrap_only_exits=sector_numbers(data['wrap_only_exits'])
        @shores=shore_numbers(data['shores'])
        @wall_exits=Array(data['wall_exits']).select { |s| s.is_a?(Integer) && s.between?(0,@width*@height-1) }
        @exits=Array(data['exits']).filter_map do |r|
          next unless r.is_a?(Array) && r.size==3 && r[0].is_a?(Integer) && r[0].between?(0,@width*@height-1)
          [r[0],enum(r[1]) || :path,r[2]==1]
        end
      end
      apply_sector_objects(data['objects'])
      Array(data['rows']).each do |side,kind,n,point|
        next unless (type=enum(kind))
        key=[side,type]
        @sector_rows[key]=n
        @sector_points[key]=point if point.is_a?(Integer) && point.between?(0,10200)
      end
      if !@seen && page==data['counts_last']
        @entry = {
          visibility: :visible, terrain: enum(data['terrain']), partial: data['partial'] == true,
          high: data['high'] == true, counts: @sector_rows.dup, deposits: data['resources']
        }
        @revision+=1
      end
      if last>page
        @sector_page+=1
        @next[:sector]=0.0
      else
        @sector_page=0
        # Inserts/removals can move an object over a page boundary. Keep
        # the latest coordinates, without duplicating a target in the list.
        objects=page.zero? ? @object_rows : @object_rows.to_h { |r| [r[0]==0 ? r[1] : r.first(3),r] }.values
        @seen = {
          visibility: :visible, terrain: enum(data['terrain']), partial: data['partial'] == true,
          ground: data['ground'] == true, water: data['water'] == true, air: data['air'] == true,
          high: data['high'] == true, counts: @sector_rows.dup, deposits: data['resources'],
          build: @sector_build, plots: @plots, exits: @exits, wall_exits: @wall_exits,
          water_edges: @water_edges, wrap_exits: @wrap_exits, marks: @marks,
          points: @sector_points, objects: objects, shores: @shores, wrap_only_exits: @wrap_only_exits
        }
        @revision+=1
        remember_navigation
      end
    end

    # Geography is sent on the first page only; later contact pages must
    # not turn its exits into an empty (impassable) remembered map.
    def remembered_navigation_page(data)
      return @seen.slice(:wrap_exits,:wrap_only_exits,:water_edges,:shores,:exits,:fresh_exits) if data['page']!=0 && @seen
      {wrap_exits:sector_numbers(data['wrap_exits']),wrap_only_exits:sector_numbers(data['wrap_only_exits']),
        shores:shore_numbers(data['shores']),
        water_edges:sector_numbers(data['water_edges']),fresh_exits:sector_numbers(data['fresh_exits']),
        exits:Array(data['exits']).filter_map do |r|
          [r[0],enum(r[1]) || :path,r[2]==1] if r.is_a?(Array) && r.size==3 &&
            r[0].is_a?(Integer) && r[0].between?(0,@width*@height-1)
        end}
    end

    def remember_navigation
      @navigation_memory[@sector]={visibility: :remembered,terrain:@seen[:terrain],
        shores:Array(@seen[:shores]).dup,
        exits:Array(@seen[:exits]).map { |s,k,_| [s,k,true] },
        wrap_exits:Array(@seen[:wrap_exits]).dup,wrap_only_exits:Array(@seen[:wrap_only_exits]).dup,water_edges:Array(@seen[:water_edges]).dup}
    end

    def shore_numbers(values)
      sector_numbers(values).select { |s| (s%@width-@sector%@width).abs+(s/@width-@sector/@width).abs==1 }.uniq
    end

    def sector_numbers(values)
      Array(values).first(4).select { |s| s.is_a?(Integer) && s.between?(0,@width*@height-1) }
    end

    def apply(type,arg,data,allied:false)
      if %i[ally_units ally_factory ally_technology].include?(type)
        return unless eliminated? && arg.first==@observation_target && observation_allies.include?(arg.first)
        return apply(type.to_s.delete_prefix('ally_').to_sym,type==:ally_units ? arg.drop(1) : arg[1],data,allied:true)
      end
      return if eliminated? && !allied && %i[units factory technology].include?(type)
      case type
      when :watch then apply_observation(arg,data)
      when :landmark
        return unless arg==@landmark
        @landmark=nil
        dest=data['sector'] if data.is_a?(Hash)
        @found=[*arg, dest.is_a?(Integer) && dest.between?(0,@width*@height-1) ? dest : nil]
      when :order
        finish_chunk(arg,data)
      when :hello
        apply_hello(data) unless arg==:superseded
      when :units
        apply_roster_page(arg, data)
      when :sector
        return unless data.is_a?(Hash) && (data['practice_view']==true)==practice_view?
        receive_observation_audio(data,@sector_sent) if practice_view? && data['sector']==@sector
        apply_sector_page(arg, data)
      when :factory
        if data.is_a?(Hash) && data['id']==arg && data['status'].is_a?(Hash)
          s=data['status']
          @factories[arg]=decode_factory(s)
          @revision+=1
        end
      when :technology
        return unless data.is_a?(Hash)
        kinds=->(key){Array(data[key]).filter_map { |v| enum(v) }}
        @technologies={known:kinds.call('known'),forbidden:kinds.call('forbidden'),available:kinds.call('available'),spells:kinds.call('spells'),
          ordered_research:kinds.call('ordered_research'),
          upgrades:(data['upgrades'].is_a?(Hash) ? data['upgrades'] : {}).to_h { |k,v| [enum(k),Array(v).filter_map { |name| enum(name) if name.is_a?(String) }] },
          researching:Array(data['research']).to_h { |id,kind,t| [id,[enum(kind),t]] }}
      when :alerts
        return unless data.is_a?(Hash) && data['notes'].is_a?(Array)
        @notice_tick=data['tick'] if data['tick'].is_a?(Integer)
        @notices.concat(data['notes'].first(Alerts::ALL_KEEP).filter_map do |t,kind,s,v,n,first_attack|
          type=Alerts::WIRE_KINDS[kind.to_s]
          next unless type && t.is_a?(Integer) && s.is_a?(Integer) && s>=0 && (!@width || s<@width*@height) && n.is_a?(Integer) && n.positive?
          if type==:siege_alert
            next unless v.is_a?(Array) && v.size==3 && World::BUILDINGS.key?(enum(v[0])) &&
              v[1].is_a?(Integer) && v[1].positive? && v[2].is_a?(Integer) && v[2].between?(0,@width*@height-1)
            v=[enum(v[0]),v[1],v[2]]
          end
          row=[t,type,s,enum(v)||v,n]
          row << true if first_attack==true && %i[attack under_attack siege_alert].include?(type)
          row
        end)
        @notices.shift([@notices.size-Alerts::ALL_KEEP,0].max)
      end
    end

    def apply_sector_objects(rows)
      Array(rows).first(8).each do |r|
        next unless r.is_a?(Array) && r[1].is_a?(Integer)
        if r[0]==0 && [7,8,9,10,11,12].include?(r.size) && enum(r[3])
          number=r[7] if r[7].is_a?(Integer) && r[7].positive?
          @object_rows<<[0,r[1],r[2],enum(r[3]),r[4],r[5],r[6],number]
          @object_rows.last << r[8] if r[5]==1 && World::BUILDINGS.key?(enum(r[3])) &&
            r[8].is_a?(Integer) && r[8].between?(0,90) && (r[8]%10).zero?
          @object_rows.last[9]=true if r[9]==true
          @object_rows.last[10]=true if r[10]==true && enum(r[3])==:dragon
          @object_rows.last[11]=r[11] if enum(r[3])==:dragon && DragonGrowth.valid_stage?(r[11])
        elsif (r[0]==1 && r.size==4 || r[0]==2 && r.size==2) && r[1].between?(0,10200)
          @object_rows<<r
        end
      end
    end

    def apply_hello(data)
      return unless data.is_a?(Hash)
      unless data.key?('seat')
        @observer=true
        @summary=nil
        @public_result=data['result']=='draw' ? :draw : data['result']
        @receipts << [:unavailable,nil] unless @orders.empty?
        @orders.clear
        observation_hello(data)
        return
      end
      size=data['size']
      e=numeric_summary(data['economy'])
      return unless e && size.is_a?(Array) && size.size==2 && size.all? { |v| v.is_a?(Integer)&&v.between?(1,64) } &&
        data['seat'].is_a?(Integer) && data['seat'].between?(0,GameRoomTableControl::MAX_SEATS-1)
      @width,@height=*size
      metres=data['metres']
      @sector_metres=metres.is_a?(Numeric) && metres.between?(1,1000) ? metres : 12
      @original=data['original']==true
      @tree=TechTree.for_layer(data['rules'])
      @number,@side,@observer=data['seat'],data['side'],false
      @practice_allowed=data['practice_allowed']==true
      if @practice_view && !@practice_allowed
        @practice_view=false
        clear_observation
      end
      @allies,@train=Array(data['allies']),Array(data['train']).filter_map { |v| enum(v) }
      @summary=e if !@summary || e[:tick]>=@summary[:tick]
      receive_participant_fates(data['fates'])
      @observation_allies=Array(data['observation_allies']).select { |s| s.is_a?(Integer) && s!=@number && @allies.include?(s) }
      if eliminated? && !observation_allies.include?(@observation_target)
        if observation_allies.empty?
          changed=@observation_target || !@roster.empty? || !@complete_scan
          @observation_target=nil
          clear_army_queries if changed
        else
          set_observation_target(observation_allies.first)
        end
        @orders.clear
      end
      @sequence=e[:sequence] if @sequence.nil? || @orders.empty? && e[:sequence]>@sequence
    end

    def finish_chunk(arg,data)
      row=@orders.first
      return unless row && row[4]==arg['n']
      result = data.is_a?(Array) && data[0]==row[4] ? STATUS[data[1]] : nil
      result=:paused if data.is_a?(Array) && data[0].nil? && data[1]=='paused'
      @orders.shift
      group=row[3]
      if row[0]==:formation
        @groups_fresh=false
        @group_scan=nil
        @last_group_ack=row[4] if result==:ok # do not trust an older in-flight roster
      end
      if result==:ok
        @sequence=row[4]
        group[:accepted]+=1
        if row[0]==:research || (row[0]==:modified && row[2].first==:research) ||
            (row[0]==:cancel_job && (row[2].nil? || row[2]==:research))
          @next[:technology]=0.0
        end
        if data[2].is_a?(Array)
          data[2].first(64).each do |op,target,ids,_,missing|
            kind=Match::KINDS[op.to_s]
            next unless kind && ids.is_a?(Array) && ids.size.between?(1,kind==:upgrade ? 64 : 1)
            next unless ids.all? { |id| id.is_a?(Integer) && (kind!=:upgrade || row[1].include?(id)) }
            decode=->(v) { v.is_a?(Array) ? v.map { |x| x.is_a?(String) ? enum(x) : x } : (v.is_a?(String) ? enum(v) : v) }
            detail=[kind,decode.call(target),ids]
            if kind==:upgrade && missing.is_a?(Array) && missing.size==2 && missing.all? { |n| n.is_a?(Integer) && n.between?(0,1_000_000) }
              detail[4]=missing
            end
            group[:details]<<detail
          end
        end
        return if @orders.first && @orders.first[3].equal?(group)
      else
        @orders.shift while @orders.first && @orders.first[3].equal?(group)
        @sequence=nil
        # A refused command may still consume its sequence number. Drain,
        # but never rebase from, a snapshot requested before this receipt.
        @jobs[:hello][1]=:superseded if @jobs.key?(:hello)
      end
      @next[:sector]=@next[:units]=@next[:hello]=0.0
      @receipts.shift if @receipts.size>=LIMIT
      details=group[:details].uniq
      if result==:resources && details.empty?
        details=[[row[0],row[2],row[1]]]
      elsif row[0]==:upgrade && group[:requested]>1
        details.each { |d| d[3]=group[:requested] }
      end
      @receipts << [result!=:ok && group[:accepted]>0 ? :partial : result || :unavailable,group[:origin],details,group[:flags]]
    end
  end
end
