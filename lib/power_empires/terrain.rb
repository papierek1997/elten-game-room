# frozen_string_literal: true
require_relative 'route_tree'

module GameRoomPowerEmpires
  # Geography of one match. Joining two adjacent sectors requires a real
  # passage, not merely adjacent coordinates. Aircraft ignore passages and
  # shorelines. Flora, barriers and guards change during play and clear the
  # route cache, so one Terrain must never be shared between two worlds.
  class Terrain
    MAX_SIDE = 64
    ROUTE_CACHE = 24
    MEDIA = [:land, :water, :air].freeze
    TYPES = [:plain, :meadow, :forest, :dense_forest, :mountain, :pass, :bridge, :ford, :marsh, :lake, :sea, :ocean, :river, :cave].freeze
    WET = [:lake, :sea, :ocean, :river, :ford, :bridge].freeze
    LAND = (TYPES - [:lake, :sea, :ocean, :river, :mountain]).freeze
    # Hundredths of a sector, measured from its centre (screen Y points south).
    # Positions are compact enough for a bounded sector reply, including two
    # different factories of the same type in the same square.
    CENTER = 50 * 101 + 50
    def self.point(x,y)
      raise ArgumentError, 'invalid local position' unless [x,y].all? { |v| v.is_a?(Integer) && v.between?(-50,50) }
      (x + 50)*101 + y + 50
    end
    def self.offset(point)
      [(point.div(101)-50)*0.01, (point%101-50)*0.01]
    end
    DEFAULT_PLOTS = [[-30,18],[30,18],[-30,-18],[30,-18]].map { |x,y| point(x,y) }.freeze
    attr_reader :width, :height, :types, :plots, :features, :sector_width

    def initialize(width, height, types:, passages:, plots:nil, layers:nil, features:nil, sector_width:12,natural:nil)
      unless [width, height].all? { |n| n.is_a?(Integer) && n.between?(1, MAX_SIDE) }
        raise ArgumentError, 'invalid map dimensions'
      end
      @width, @height, @size = width, height, width * height
      raise ArgumentError, 'invalid terrain' unless types.length == @size && types.all? { |t| TYPES.include?(t) }
      @types = types.dup
      @natural=natural
      @barriers={}
      @guards={}
      @features,@layers,@sector_width=features,layers,sector_width
      raise ArgumentError, 'invalid map layers' if layers && layers.size!=@size || features && features.size!=@size
      @plots = if plots
        raise ArgumentError, 'invalid building plots' unless plots.size==@size && plots.all? { |p| p.is_a?(Array) &&
          p.all? { |v| v.is_a?(Integer) && v.between?(0,10200) } }
        plots.map { |p| p.dup.freeze }.freeze
      else
        @types.map { |t| LAND.include?(t) ? DEFAULT_PLOTS : [].freeze }.freeze
      end
      @edges = Array.new(@size) { [] }
      @passages = {}
      @wrapped_exits=Array.new(@size) { [] }
      direct=Array.new(@size) { [] }
      passages.each do |a, b, kind, portal|
        unless sector?(a) && sector?(b) && (distance(a, b) == 1 || portal &&
          (a/width==b/width && (a%width-b%width).abs==width-1 || a%width==b%width && (a/width-b/width).abs==height-1))
          raise ArgumentError, 'a passage must connect adjacent sectors'
        end
        @passages[[a,b]] = @passages[[b,a]] = (kind || :path)
        if portal
          @wrapped_exits[a] << b unless @wrapped_exits[a].include?(b)
          @wrapped_exits[b] << a unless @wrapped_exits[b].include?(a)
        else
          direct[a] << b
          direct[b] << a
        end
        @edges[a] << b unless @edges[a].include?(b)
        @edges[b] << a unless @edges[b].include?(a)
      end
      @edges.each { |row| row.sort!.freeze }.freeze
      @wrapped_exits.each(&:freeze).freeze
      @wrap_only_exits=@wrapped_exits.each_with_index.map { |row,s| (row-direct[s]).freeze }.freeze
      @nearby = Array.new(@size) do |s|
        x, y = s % width, s / width
        [locate(x - 1, y), locate(x + 1, y), locate(x, y - 1), locate(x, y + 1)].compact.freeze
      end.freeze
      if @layers
        @incoming=[:water,:air].to_h do |medium|
          reverse=Array.new(@size) { [] }
          @size.times do |s|
            next unless occupiable?(s,medium)
            candidates=@nearby[s]
            if candidates.all? { |v| occupiable?(v,medium) }
              x,y=s%width,s/width
              candidates=candidates+[locate(x-1,y-1),locate(x-1,y+1),locate(x+1,y-1),locate(x+1,y+1)].compact
            end
            candidates.each { |v| reverse[v] << s if occupiable?(v,medium) }
          end
          [medium,reverse]
        end
      end
      @routes,@sight={},{}
    end

    def sector?(s)
      s.is_a?(Integer) && s.between?(0, @size - 1)
    end

    def locate(x, y)
      y * @width + x if x.between?(0, @width - 1) && y.between?(0, @height - 1)
    end

    def distance(a, b)
      ((a % @width) - (b % @width)).abs + ((a / @width) - (b / @width)).abs
    end

    def adjacent(sector)
      @nearby.fetch(sector)
    end
    def original?; !@layers.nil?; end
    def crossing(a,b); @passages[[a,b]]; end
    def exits(s); @edges.fetch(s); end
    def wrapped_exits(s); @wrapped_exits.fetch(s); end
    def wrap_only_exits(s); @wrap_only_exits.fetch(s); end
    def height_at(s); @layers && @layers[s][1] ? 1 : 0; end

    # Both the editor and a running game use the same low, land-only /
    # water-only boundary. A bridge carrying both kinds of traffic is
    # not a landing site. The flight bit is irrelevant.
    def self.shore_pair?(a,b)
      a&=3
      b&=3
      (a==1 && b==2) || (a==2 && b==1)
    end

    def shore_mask(s)
      return 0 unless height_at(s).zero?
      return @layers[s][0] if @layers
      (occupiable?(s,:land) ? 1 : 0) | (occupiable?(s,:water) ? 2 : 0)
    end
    # The two terrain multipliers are for walking and flying. Open ocean
    # often explicitly sets walking speed to zero; ships keep their speed.
    def speed(s,medium); @layers && medium!=:water ? @layers.fetch(s)[2][medium==:air ? 1 : 0] : 100; end
    def cover(s,medium); @layers ? @layers.fetch(s)[3][medium==:air ? 1 : 0] : 0; end
    def sight_from(s,height,waterborne)
      @sight[[s,height,waterborne]] ||= begin
        x,y=s%width,s/width
        neighbours=[-1,0,1].product([-1,0,1]).filter_map { |dx,dy| locate(x+dx,y+dy) unless dx.zero? && dy.zero? }
        ([s]+neighbours.select do |p|
          h=height_at(p)
          height>h || height==h && (waterborne || occupiable?(p,:water) || occupiable?(s,:water) ||
            @edges[s].include?(p) || @edges[s].any? { |v| @edges[v].include?(p) })
        end).freeze
      end
    end
    def flora(s,trees,meadows)
      return unless @natural && @natural[s]
      previous=@types[s]
      @types[s] = trees>=7 ? :dense_forest : (trees.positive? ? :forest : (meadows.positive? ? :meadow : :plain))
      @routes.clear if (previous==:dense_forest)!=(@types[s]==:dense_forest)
    end
    def barrier(a,b,team_or_wall)
      key=[a,b].minmax
      team_or_wall.nil? ? @barriers.delete(key) : @barriers[key]=team_or_wall
      @routes.clear
    end
    def guard(a,b,teams)
      key=[a,b].minmax
      teams ? @guards[key]=teams : @guards.delete(key)
      @routes.clear
    end
    def passable?(a,b,team)
      return false if @types[a]==:dense_forest && @types[b]==:dense_forest
      key=[a,b].minmax
      (!@guards[key] || @guards[key].all? { |t| t==team }) && (!@barriers.key?(key) || @barriers[key]==team)
    end

    def occupiable?(sector, medium)
      return false unless sector?(sector)
      return medium==:land if @types[sector]==:cave
      if @layers
        bit={land:1,water:2,air:4}[medium]
        return bit && (@layers[sector][0] & bit)!=0
      end
      terrain = @types[sector]
      case medium
      when :air then true
      when :water then WET.include?(terrain)
      when :land then LAND.include?(terrain)
      else false
      end
    end

    # Share a reverse tree; diagonal flight/sailing uses physical length,
    # not a count that makes a zigzag as cheap as a straight route.
    def routes_to(to, medium,team=nil)
      return unless occupiable?(to, medium)
      key = [to,medium,(@barriers.empty? && @guards.empty? || medium!=:land ? nil : team)]
      if (cached = @routes.delete(key))
        @routes[key] = cached
        return cached
      end
      if medium!=:land && @incoming
        hops,distances=RouteTree.weighted(@size,to,@width,@incoming.fetch(medium)) { |s| occupiable?(s,medium) }
        @routes.shift if @routes.size>=ROUTE_CACHE
        return @routes[key]=[hops.freeze,distances.freeze].freeze
      end
      next_hop = Array.new(@size)
      distance=Array.new(@size)
      next_hop[to] = to
      distance[to]=0
      queue = [to]
      front = 0
      while front < queue.length
        s = queue[front]
        front += 1
        neighbors = medium == :land ? @edges[s] : (@incoming ? @incoming[medium][s] : @nearby[s])
        neighbors.each do |other|
          next unless next_hop[other].nil? && occupiable?(other, medium)
          next if medium==:land && !passable?(s,other,team)
          next_hop[other] = s
          distance[other]=distance[s]+1
          queue << other
        end
      end
      @routes.shift if @routes.size >= ROUTE_CACHE
      @routes[key] = [next_hop.freeze,distance.freeze].freeze
    end
    def flow(to,medium,team=nil); routes_to(to,medium,team)&.first; end

    def next_step(from, to, medium,team=nil)
      return unless sector?(from)
      flow(to, medium,team)&.[](from)
    end
  end
end
