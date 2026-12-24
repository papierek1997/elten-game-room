# frozen_string_literal: true
module GameRoomPowerEmpires
  # A commander's chart contains only what its army has actually observed.
  # An exit can lead across the edge of a wraparound map. Conversely, two
  # adjacent squares need not have a road between them.
  class Scouting
    attr_reader :seen,:exits,:wet,:blocked_exits
    def initialize(width,height)
      @width,@height=width,height
      @blocked_exits={}
      @seen,@exits,@wet,@land,@air,@high,@visited={},{},{},{},{},{},{}
      @near=Array.new(width*height) do |s|
        x,y=s%width,s/width
        [[x-1,y],[x+1,y],[x,y-1],[x,y+1]].filter_map { |xx,yy| yy*width+xx if xx.between?(0,width-1) && yy.between?(0,height-1) }.freeze
      end
    end
    def observe(s,info,tick)
      @seen[s]=tick
      @land[s],@wet[s],@air[s]=info.values_at(:ground,:water,:air)
      @high[s]=info[:high]
      @blocked_exits[s]=info.fetch(:exits).filter_map { |to,_,open| to unless open }
      @exits[s]=info.fetch(:exits).filter_map { |to,_,open| to if open }
    end
    def begin_turn(units,tick)
      units.each { |u| @visited[u[2]]=tick unless u[5]&.first==:aboard }
      @paths={}
      @route_sectors={}
    end
    def adjacent(s); @near.fetch(s); end
    def land?(s); @land[s]; end
    def air?(s); @air[s]; end
    def low_shore?(s); @land[s] && !@high[s]; end
    def travelled(medium,start)
      @paths[[medium,start]] ||= begin
        found={start=>0}; queue=[start]; i=0
        while i<queue.size
          at=queue[i]; i+=1
          next unless @seen.key?(at)
          edges=medium==:land ? Array(@exits[at]) : adjacent(at)
          edges.each do |next_s|
            next if found.key?(next_s) || blocked?(medium,next_s)
            found[next_s]=found[at]+1; queue<<next_s
          end
        end
        found
      end
    end
    def frontier(route,medium)
      if medium==:water
        # A boat scouts FROM known water, not by sailing onto every still
        # unseen hill. Landings can then reveal the top of such a hill.
        return route.keys.select { |s| @wet[s] && !@visited.key?(s) && adjacent(s).any? { |v| !@seen.key?(v) } }
      end
      fresh=route.keys.reject { |s| @seen.key?(s) }
      return fresh unless fresh.empty?
      # From below a hill the square itself may already be known, but the
      # land beyond it is not. Stand on it before assuming the island ends.
      route.keys.select { |s| !@visited.key?(s) && (medium==:land ? Array(@exits[s])+adjacent(s) : adjacent(s)).any? { |v| !@seen.key?(v) } }
    end
    def neighbours(medium,s); medium==:land ? Array(@exits[s]) : adjacent(s); end
    def age(s); @visited.fetch(s,-1); end
    # All shortest known approaches, including ties. An economic order must
    # not assume the engine will pick the safe branch of an equal-length fork.
    def route_sectors(medium,from,to)
      @route_sectors[[medium,from,to]] ||= begin
        reach=travelled(medium,from)
        if reach.key?(to)
          parents=Hash.new { |h,k| h[k]=[] }
          reach.each_key do |at|
            edges=medium==:land ? Array(@exits[at]) : adjacent(at)
            edges.each { |s| parents[s]<<at if reach[s]==reach[at]+1 }
          end
          found={to=>true}; queue=[to]; i=0
          while i<queue.size
            parents[queue[i]].each { |s| unless found[s];found[s]=true;queue<<s;end }
            i+=1
          end
          found.keys
        else
          []
        end
      end
    end
    def travelled_avoiding(medium,start,excluded,edge:nil)
      found={start=>0}; queue=[start]; i=0
      while i<queue.size
        at=queue[i]; i+=1
        next unless @seen.key?(at)
        edges=medium==:land ? Array(@exits[at]) : adjacent(at)
        edges.each do |s|
          next if excluded.include?(s) || found.key?(s) || blocked?(medium,s) || edge && [at,s].minmax==edge.sort
          found[s]=found[at]+1; queue<<s
        end
      end
      found
    end
    private
    def blocked?(medium,s)
      {land:@land,water:@wet,air:@air}.fetch(medium)[s]==false
    end
  end
end
