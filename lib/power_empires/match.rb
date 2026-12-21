# frozen_string_literal: true
require 'json'
require_relative 'world'
require_relative 'alerts'

module GameRoomPowerEmpires
  # Match/authority generation and size are checked by the Communications
  # envelope before dispatch. The authenticated account is supplied separately
  # from the packet. No client supplies its own seat, balance or result.
  class Match
    KINDS = [:contextual, :formation, :train, :train_once, :stop_training, :cancel_training, :rally, :build, :upgrade, :attach_tower, :cancel_attachment, :work, :gather,
      :move, :scout, :search, :repeat_search, :position, :tend, :hold, :fold_wings, :spread_wings, :focus_fire, :siege, :advance, :waypoint, :patrol, :resume_build, :stop, :research, :cast, :repair, :repair_all, :embark, :load, :load_all, :unload, :resign, :modified, :cancel_job, :block, :mode_defensive, :mode_offensive, :auto_gather, :auto_repair,
      :pause_research,:resume_research,:pause_upgrade,:resume_upgrade,:refit,:cancel_refit,:deck_mode,:deck_assign,:deck_cast,:unload_here,:deliver].to_h { |a| [a.to_s.freeze, a] }.freeze
    UNIT_KEYS = Training::UNITS.keys.to_h { |a| [a.to_s.freeze, a] }.freeze
    BUILDING_KEYS = World::BUILDINGS.keys.to_h { |a| [a.to_s.freeze, a] }.freeze
    TECH_KEYS = Development::TECH.keys.to_h { |a| [a.to_s.freeze,a] }.freeze
    SPELL_KEYS = Development::MAGIC.keys.to_h { |a| [a.to_s.freeze,a] }.freeze
    PER_PAGE = 3
    # A foundation cannot be split into independent orders. Long runs of
    # selected workers fit in one ordinary message with a bounded expansion.
    def self.wire_ids(kind,ids,target)
      return ids unless (OrderQueue.foundation?(kind,target) || kind.to_s=='search') && ids.is_a?(Array) && ids.size>64
      return nil unless ids.size<=256 && ids.all? { |n| n.is_a?(Integer) && n.between?(1,2**31-1) } && ids.uniq.size==ids.size
      # Preserve selection order: the first builder is significant to command validation.
      runs=ids.chunk_while { |a,b| b==a+1 }.map { |g| g.one? ? g.first : [g.first,g.last] }
      JSON.generate(runs).bytesize<=800 ? {'runs'=>runs} : nil
    end
    def self.expand_ids(value)
      return unless value.keys==['runs'] && (runs=value['runs']).is_a?(Array) && runs.size.between?(1,256)
      ids=[]
      runs.each do |r|
        a,b=r.is_a?(Integer) ? [r,r] : r
        return unless (r.is_a?(Integer) || r.is_a?(Array) && r.size==2) && a.is_a?(Integer) && b.is_a?(Integer) &&
          a.between?(1,2**31-1) && b.between?(a,2**31-1) && ids.size+b-a+1<=256
        a.upto(b) { |id| ids<<id }
      end
      ids if ids.size==ids.uniq.size
    end
    attr_reader :world

    def initialize(world, accounts,spectators:false,practice:nil)
      unless accounts.size == world.seats && accounts.all? { |name| name.is_a?(String) && !name.empty? }
        raise ArgumentError, 'invalid seat names'
      end
      @seat = accounts.map(&:downcase).each_with_index.to_h
      raise ArgumentError, 'duplicate seat' unless @seat.size == accounts.size
      @world = world
      @spectators=spectators==true
      @practice=practice
      @last = Array.new(accounts.size)
      @confirmations=Array.new(accounts.size) { [] }
    end

    def receive(sender, body)
      seat = @seat[sender.to_s.downcase]
      return [nil, 'spectator'] unless seat
      return [nil, 'invalid'] unless body.is_a?(Hash) && body.keys.sort_by(&:to_s) == %w[cmd ids n target]
      n, ids, target = body.values_at('n', 'ids', 'target')
      return [nil, 'invalid'] unless n.is_a?(Integer) && n.between?(1, 2**53-1)
      return @last[seat].dup if @last[seat] && @last[seat][0] == n
      kind = KINDS[body['cmd']]
      group=OrderQueue.foundation?(kind,target) || kind==:search
      ids=Match.expand_ids(ids) if group && ids.is_a?(Hash)
      return [n, 'invalid'] unless kind && ids.is_a?(Array) && (kind==:resign ? ids.empty? && target.nil? : ids.size.between?(1,group ? 256 : 64)) &&
        ids.all? { |id| id.is_a?(Integer) && id.positive? }
      if kind==:modified
        return [n,'invalid'] unless target.is_a?(Array) && target.size==3 && [1,2,3].include?(target[2])
        op=KINDS[target[0]]
        return [n,'invalid'] unless OrderQueue::MODIFIABLE.include?(op)
        target=[op,decode_argument(op,target[1]),target[2]]
      else
        target=decode_argument(kind,target)
      end
      result = @world.command(seat, n, kind, ids, target)
      reply = [n, result.to_s]
      unless [:duplicate, :gap, :sequence].include?(result)
        @last[seat]=reply.freeze
        @confirmations[seat]=result==:ok ? @world.order_confirmation(seat) : []
      end
      reply.dup
    end
    def order_confirmation(sender,sequence)
      seat=@seat[sender.to_s.downcase]
      seat && @last[seat]&.first==sequence ? @confirmations[seat] : []
    end
    def order_receipt(sender,body)
      result=receive(sender,body)
      result+[order_confirmation(sender,result.first)]
    end
    def decode_argument(kind,target)
      case kind
      when :cancel_job
        target={'construction'=>:construction,'upgrade'=>:upgrade,'research'=>:research}.fetch(target,false) unless target.nil?
      when :train, :train_once then target = UNIT_KEYS[target]
      when :upgrade then target=UNIT_KEYS[target] || BUILDING_KEYS[target]
      when :focus_fire,:siege
        target=[target[0],UNIT_KEYS[target[1]] || BUILDING_KEYS[target[1]],*target.drop(2)] if target.is_a?(Array) && target.size.between?(2,3)
      when :research,:refit then target = TECH_KEYS[target]
      when :deck_mode then target=FleetRules::MODES.find { |v| v.to_s==target }
      when :cast,:deck_cast
        if target.is_a?(Array) && target.one?
          target=[SPELL_KEYS[target.first]]
        elsif target.is_a?(Array) && target.size.between?(2,4)
          target=[SPELL_KEYS[target[0]],target[1],*target.drop(2).map { |t| t.is_a?(Integer) ? t : UNIT_KEYS[t] || BUILDING_KEYS.fetch(t,false) }]
        end
      when :build
        target=[BUILDING_KEYS[target[0]],*target.drop(1)] if target.is_a?(Array) && target.size.between?(2,3)
      end
      target
    end
    private :decode_argument

    def practice_allowed?(sender)
      !@practice.nil? && @seat[sender.to_s.downcase]==@practice
    end
    def view(sender, sector:, page: 0, point:nil,listener:nil,full:false)
      seat = @seat[sender.to_s.downcase]
      return { 'tick' => @world.tick, 'result' => @world.outcome } unless seat
      return unless [true,false].include?(full) && (!full || practice_allowed?(sender))
      data=sector_projection(seat,sector:sector,page:page,point:point,listener:listener,omniscient:full)
      return data unless data && full
      data['practice_view']=true
      data['tick']=world.tick
      data['fx']=world.observe_audio(sender,nil,0,listener || sector) if page.zero?
      data
    end

    def sector_projection(seat,sector:,page:0,point:nil,listener:nil,watching:false,omniscient:false)
      return unless @world.map.sector?(sector) && page.is_a?(Integer) && page >= 0
      return unless listener.nil? || @world.map.sector?(listener)
      return unless point.nil? || point.is_a?(Integer) && point.between?(0,10200)
      data = @world.survey(seat, sector, positions:true,omniscient:omniscient)
      # More kinds/players than fit on a network page must not cause a
      # fragmented latest-only packet. Page just that sector on demand.
      rows = (data[:counts] || {}).map { |(owner, type), n| [owner, type.to_s, n,data[:points][[owner,type]]] }.sort
      objects=data[:visibility]==:visible ? @world.published_objects(seat,sector,omniscient:omniscient,include_own:watching) : []
      remembered=(data[:last_contacts] || {}).map { |(side,k),n| [side,k,n] }
      last = [0, ([rows.size,objects.size,remembered.size].max - 1).div(PER_PAGE)].max
      page = [page, last].min
      view={ 'sector' => sector, 'visibility' => data[:visibility],
        'terrain' => data[:terrain], 'partial'=>data[:partial], 'ground'=>data[:ground], 'water'=>data[:water], 'air'=>data[:air], 'high'=>data[:high], 'resources' => data[:deposits], 'rows' => rows.slice(page * PER_PAGE, PER_PAGE) || [],
        'objects'=>objects.slice(page*PER_PAGE,PER_PAGE) || [],'memory'=>remembered.slice(page*PER_PAGE,PER_PAGE) || [],
        'page' => page, 'last' => last,'counts_last'=>[(rows.size-1).div(PER_PAGE),0].max,
        'build' => !watching && page==0 ? @world.build_choices(seat,sector) : [] }
      unless watching
        view['economy']=@world.summary(seat)
        view['receipt']=@last[seat] && @last[seat]+[@confirmations[seat]]
      end
      if page.zero?
        @world.audio_listener(seat,listener || sector) unless watching
        view['water_edges']=data[:water_edges] unless Array(data[:water_edges]).empty?
        view['wrap_exits']=data[:wrap_exits] unless Array(data[:wrap_exits]).empty?
        view['wrap_only_exits']=data[:wrap_only_exits] unless Array(data[:wrap_only_exits]).empty?
        view['fresh_exits']=data[:fresh_exits] unless Array(data[:fresh_exits]).empty?
        view['shores']=data[:shores] unless Array(data[:shores]).empty?
        view['marks']=@world.terrain_marks(seat,sector,omniscient:omniscient) if data[:visibility]==:visible
        view['ambient']=@world.ambient_sources(seat,listener || sector,point,omniscient:omniscient)
        view['plots']=data[:plots]
        view['wall_exits']=data[:wall_exits] if Array(view['build']).any? { |k| %i[earthwork wall gate].include?(k) }
        view['exits']=data[:exits]&.map { |s,k,open| [s,k.to_s,open ? 1 : 0] }
      end
      view
    end
    private :sector_projection

    # Queries are not simulation orders and do not consume order numbers.
    # A spectator receives public clock/result, never fabricated empty stock
    # or an implied seat zero. Never echo unrecognised client data.
    def query(sender,type,arg=nil)
      seat=@seat[sender.to_s.downcase]
      return observer_query(sender,type,arg) if seat.nil?
      case type
      when 'hello'
        {'seat'=>seat,'practice_allowed'=>practice_allowed?(sender),'side'=>world.team_for(seat),'rules'=>world.tree.layer,'original'=>world.original_board?,'size'=>[world.map.width,world.map.height],'metres'=>world.map.sector_width,'tick'=>world.tick,
          'economy'=>world.summary(seat),'allies'=>@seat.values.select { |s| world.allied?(s,seat) },
          'train'=>Training::UNITS.keys.select { |kind| world.can_plan_train?(seat,kind) },
          'fates'=>world.participant_fates,'observation_allies'=>world.observation_allies(seat)}
      when 'ally_units','ally_factory','ally_technology'
        return unless arg.is_a?(Array) && world.observation_allies(seat).include?(arg.first)
        ally=arg.first
        if type=='ally_units' && arg.size==3
          world.roster_window(ally,*arg.drop(1))
        elsif type=='ally_factory' && arg.size==2 && arg[1].is_a?(Integer)
          status=world.factory(ally,arg[1])
          {'id'=>arg[1],'status'=>status} if status
        elsif type=='ally_technology' && arg.size==1
          query(@seat.key(ally),'technology')
        end
      when 'sector'
        view(sender,sector:arg[0],page:arg[1],point:arg[2],listener:arg[3],full:arg.size==5 ? arg[4] : false) if arg.is_a?(Array) && arg.size.between?(2,5)
      when 'landmark'
        { 'sector'=>world.find_sector(seat,*arg) } if arg.is_a?(Array) && arg.size==3
      when 'roster'
        # Eight entity rows including their current orders fit even at the
        # maximum supported ID/coordinate sizes. Each page identifies itself.
        world.roster_page(seat,arg)
      when 'units'
        world.roster_window(seat,*arg) if arg.is_a?(Array) && arg.size==2
      when 'factory'
        return unless arg.is_a?(Integer) && arg.positive?
        status=world.factory(seat,arg)
        {'id'=>arg,'status'=>status} if status
      when 'technology'
        tech=world.technologies(seat)
        {'known'=>tech[:known],'forbidden'=>tech[:forbidden],'research'=>tech[:researching].map { |id,(kind,time)| [id,kind,time] },
          'available'=>tech[:available],'upgrades'=>tech[:upgrades],'spells'=>tech[:spells]}
      when 'alerts'
        # Important, owner-only messages on the reliable lane. The far end
        # never has to reconstruct a sentence from dozens of individual hits.
        notes=world.take_events(seat).select { |_,kind,_,value,_|
          Alerts.report?(kind,value) }
        {'tick'=>world.tick,'notes'=>notes.last(Alerts::ALL_KEEP)}
      end
    end

    def sound_frame(sender)
      seat=@seat[sender.to_s.downcase]
      @world.take_activity(seat) unless seat.nil?
    end

    private
    def observer_query(sender,type,arg)
      public={'tick'=>world.tick,'result'=>world.outcome}
      return public unless @spectators
      if type=='hello'
        return public.merge('watch'=>true,'size'=>[world.map.width,world.map.height],
          'rules'=>world.tree.layer,'original'=>world.original_board?,'metres'=>world.map.sector_width,'seats'=>world.seats)
      end
      return public unless type=='watch' && arg.is_a?(Array) && arg.size.between?(4,6)
      perspective,generation,sector,page,point,listener=arg
      return unless generation.is_a?(Integer) && generation.between?(0,2**53-1)
      return unless perspective.nil? || perspective.is_a?(Integer) && perspective.between?(0,world.seats-1)
      view=sector_projection(perspective || 0,sector:sector,page:page,point:point,listener:listener,
        watching:true,omniscient:perspective.nil?)
      return unless view
      view['fx']=world.observe_audio(sender,perspective,generation,listener || sector) if page.zero?
      view.merge(public).merge('perspective'=>perspective,'generation'=>generation)
    end
  end
end
