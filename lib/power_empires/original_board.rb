# frozen_string_literal: true
require 'base64'
require 'json'
require 'zlib'
require_relative 'terrain'
require_relative 'original_layouts'

module GameRoomPowerEmpires
  # Select each random block independently. Pre-generating one version of a
  # map per seed loses combinations (one original map alone has 2**59).
  class OriginalBoard
    SURFACE={'_forest'=>:forest,'_dense_forest'=>:dense_forest,'_meadows'=>:meadow,
      'big_bridge'=>:bridge,'mountain_pass'=>:pass,'mountain'=>:mountain,'river'=>:river,
      'lake'=>:lake,'sea'=>:sea,'ocean'=>:ocean,'ford'=>:ford,'marsh'=>:marsh}.freeze
    RESOURCE={'goldmine'=>0,'wood'=>1,'quarry'=>2}.freeze
    # Gold in percent of the original layout. On these island maps computer
    # players exhaust their home island and never ferry workers elsewhere,
    # so two normal commanders could stall with no gold left to fight.
    GOLD_PERCENT={'jl6'=>125,'jl7'=>125}.freeze
    INTS=%w[square_width nb_columns nb_lines nb_meadows_by_square nb_players_min nb_players_max
      timer_coefficient global_food_limit scenario].freeze
    COLLECTIONS=%w[starting_squares starting_units additional_meadows remove_meadows water ground no_air high_grounds].freeze
    EMPTY=[].freeze
    attr_reader :map, :players, :neutrals, :min, :max, :limit, :objectives, :intro, :timer, :exits,
      :deposits, :objects, :cuts, :id, :branches

    def initialize(id, rng:, choices:nil)
      @id=id.to_s
      data=JSON.parse(Zlib.inflate(Base64.strict_decode64(OriginalLayouts::DATA.fetch(@id))))
      @ints={'square_width'=>12,'nb_players_min'=>1,'nb_players_max'=>1,'nb_meadows_by_square'=>0,
        'global_food_limit'=>80,'timer_coefficient'=>1}
      @groups=COLLECTIONS.to_h { |k| [k,[]] }
      @surface,@speed,@cover,@start_stock,@deposit_specs,@edge_specs,@trigger_specs={},{},{},[],[],[],[]
      @players,@neutrals,@objectives,@intro,@branches=[],[],[],[],[]
      data.each do |row|
        if row[0]=='choice'
          alternatives=row[1]
          index=@branches.size
          @branches << alternatives.size
          n=choices ? choices.fetch(index,0) : rng.rand(alternatives.size)
          raise ArgumentError, 'invalid map alternative' unless n.between?(0,alternatives.size-1)
          alternatives.fetch(n).each { |instruction| read(instruction) }
        else
          read(row)
        end
      end
      return if @cuts
      @width,@height=@ints.values_at('nb_columns','nb_lines')
      @min,@max,@timer,@limit=@ints.values_at('nb_players_min','nb_players_max','timer_coefficient','global_food_limit')
      @groups['starting_squares'].each { |s| @players << start(@start_stock,@groups['starting_units'],s) }
      raise ArgumentError, 'insufficient map starts' unless @players.size>=@max && @min<=@max
      @trigger_specs.each { |spec| attach_trigger(spec) }
      make_geography
    end

    def materials; @id=='jl4' ? 3 : 2; end

    def number(label)
      m=/\A([a-z])(\d+)\z/.match(label.to_s)
      return unless m
      x=m[1].ord-97
      y=@height-m[2].to_i
      y*@width+x if x.between?(0,@width-1) && y.between?(0,@height-1)
    end
    def coordinate(n)
      (97+n%@width).chr+(@height-n/@width).to_s
    end

    # Deposits occupy the first positions, followed by the building plots.
    # An editor preview needs just this sector, without creating a world.
    def self.each_feature_point(width,height,width_units,s,count,positions=nil)
      return positions.each_with_index { |point,i| yield i,point } if positions
      return if count.zero?
      ax=s%width*10+5-width*5
      ay=(height-1-s/width)*10+5-height*5
      dist=Integer.sqrt(ax*ax+ay*ay)
      shift=dist.zero? ? 0 : OriginalLayouts::ACOS.fetch((ax*100).div(dist)+100)*(ay>0 ? 1 : -1)
      count.times do |i|
        degrees=(360*i/count+shift)%360
        r=count==1 ? 0 : width_units*35/100
        x=(r*OriginalLayouts::COS.fetch(degrees)).div(1000)
        y=(r*OriginalLayouts::SIN.fetch(degrees)).div(1000)
        point=Terrain.point((x*100.0/width_units).round,(-y*100.0/width_units).round)
        yield i,point
      end
    end

    private
    def read(row)
      op,*args=row
      case op
      when *INTS then @ints[op]=Integer(args.fetch(0))
      when *COLLECTIONS then @groups.fetch(op).concat(args)
      when 'title' then nil # author code is not a spoken map name
      when 'cut_scene_chapter' then @cuts=[]
      when 'sequence' then @cuts.concat(args.map(&:to_i))
      when 'objective' then @objectives=args.map(&:to_i)
      when 'intro' then @intro=args.map(&:to_i)
      when 'starting_resources' then @start_stock=args.map { |v| Integer(v) }
      when 'west_east','south_north'
        kind,*squares=args
        @edge_specs << [op=='west_east',kind.to_sym,squares]
      when 'terrain'
        t,*squares=args
        squares.each { |s| @surface[s]=SURFACE.fetch(t) }
      when 'cover','speed'
        a,b,*squares=args
        values=[(Float(a)*100).to_i,(Float(b)*100).to_i].freeze
        target=op=='speed' ? @speed : @cover
        squares.each { |s| target[s]=values }
      when *RESOURCE.keys
        qty,*squares=args
        squares.each { |s| @deposit_specs << [s,RESOURCE.fetch(op),Integer(qty)] }
      when 'player','computer','computer_only'
        stock=args.take_while { |v| /\A-?\d+(?:\.\d+)?\z/.match?(v) }
        (op=='player' ? @players : @neutrals) << start(stock.map { |v| Integer(v) },args.drop(stock.size),nil)
      when 'trigger'
        tree=[[]]
        args.each do |token|
          case token
          when '(' then tree << []
          when ')' then child=tree.pop; tree.last << child
          else tree.last << token
          end
        end
        raise ArgumentError, 'invalid map event' unless tree.size==1 && tree.first.size==3
        @trigger_specs << tree.first
      else raise ArgumentError, "unknown map instruction: #{op}"
      end
    end

    def start(stock,tokens,sq)
      entries=[]
      count=1
      tokens.each do |v|
        case v
        when /\A[a-z]\d+\z/ then sq=v; count=1
        when /\A\d+\z/ then count=Integer(v)
        when /\A-/ then entries << [nil,v,nil]
        else entries << [sq,v,count]; count=1
        end
      end
      [stock,entries,[]]
    end
    def attach_trigger(triple)
      owners,condition,action=triple
      Array(owners).each do |name|
        targets=case name
        when 'all' then @players+@neutrals
        when 'players' then @players
        when 'computers' then @neutrals
        when /\A(player|computer)(\d+)\z/
          arr=$1=='player' ? @players : @neutrals
          [arr.fetch(Integer($2)-1)]
        else raise ArgumentError, 'unknown map trigger owner'
        end
        targets.each { |s| s[2] << [condition,action] }
      end
    end

    def make_geography(design:nil)
      size=@width*@height
      @objects=Array.new(size) { [] }
      mats=materials
      @deposits={}
      @deposit_specs.each do |name,material,qty|
        s=number(name)
        next unless s # The original ignores deposits outside the board.
        qty=(qty*GOLD_PERCENT.fetch(@id,100)+50)/100 if material==RESOURCE['goldmine']
        @objects[s] << [material,qty]
        (@deposits[s] ||= Array.new(mats,0))[material]+=qty
      end
      meadows=Array.new(size,@ints.fetch('nb_meadows_by_square'))
      @groups.fetch('additional_meadows').each { |a| meadows[number(a)]+=1 }
      @groups.fetch('remove_meadows').each { |a| s=number(a); meadows[s]-=1 if meadows[s]>0 }
      woods=Array.new(size,0)
      @objects.each_with_index do |v,s|
        woods[s]=v.count { |k,_| k==1 }
        meadows[s].times { v << [:meadow,0] }
      end
      sets=%w[water ground no_air high_grounds].to_h { |k| [k,@groups.fetch(k).to_h { |s| [s,true] }] }
      plots=Array.new(size) { [] }
      types,layers=[],[]
      width_units=@ints.fetch('square_width')*1000
      @objects.each_with_index do |objects,s|
        name=coordinate(s)
        wet=sets['water'].key?(name)
        mask=(!wet || sets['ground'].key?(name) ? 1 : 0) | (wet ? 2 : 0) | (sets['no_air'].key?(name) ? 0 : 4)
        mask=design[s].fetch('mask') if design
        layers << [mask,sets['high_grounds'].key?(name),@speed.fetch(name,[100,100]),@cover.fetch(name,[0,0])]
        types << @surface.fetch(name) { woods[s]>=7 ? :dense_forest : (woods[s]>0 ? :forest : (meadows[s]>0 ? :meadow : :plain)) }
        OriginalBoard.each_feature_point(@width,@height,width_units,s,objects.size,design && design[s]['points']) do |i,point|
          row=objects[i]
          row << point
          plots[s] << point if row[0]==:meadow
        end
      end
      @exits=[]
      @edge_specs.each do |east,kind,squares|
        squares.each do |label|
          a=number(label)
          next if a.nil?
          x,y=a%@width,a/@width
          b=east ? (y*@width+(x+1)%@width) : (((y-1)%@height)*@width+x)
          am,bm=layers[a][0],layers[b][0]
          next if design && (am & bm & 1).zero?
          next if (am&2)!=(bm&2) && ((am&1)==0 || (bm&1)==0)
          @exits << [a,b,kind,east ? x==@width-1 : y==0]
        end
      end
      @map=Terrain.new(@width,@height,types:types,passages:@exits,plots:plots,layers:layers,
        features:@objects,sector_width:@ints.fetch('square_width'),natural:types.map.with_index { |_,s|
          !@surface.key?(coordinate(s)) || %i[meadow forest dense_forest].include?(@surface[coordinate(s)]) })
    end
  end
end
