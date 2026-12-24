# frozen_string_literal: true
require_relative 'terrain'
require_relative 'original_board'

module GameRoomPowerEmpires
  # A lobby game and an offline mission enter the very same world builder.
  module Scenarios
    NAMES = [:crossroads, :riverlands, :highlands].freeze
    module_function

    def original(name,seats,seed:,mission:false)
      raise ArgumentError,'invalid seed' unless seed.is_a?(Integer) && seed.between?(0,2**31-1)
      rng=Random.new(seed)
      board=OriginalBoard.new(name,rng:rng)
      raise ArgumentError,'not a playable map' if board.cuts || mission!=board.id.include?('/')
      raise ArgumentError,'player count outside map limits' unless seats.is_a?(Integer) && seats.between?(board.min,board.max)
      played=mission ? board.players.first(seats) : board.players.sample(seats,random:rng)
      sides=played+board.neutrals
      # Fixed-army necromancer lessons: no mill or forge can be constructed.
      # Grant the agreed arrow research without weakening the authored enemies.
      if mission && %w[campaign/8 campaign/9].include?(board.id)
        resources,army,triggers=sides.first
        sides[0]=[resources,[[nil,'archer_weapon',1],[nil,'incendiary',1]]+army,triggers]
      end
      starts=sides.map { |_,force,_| board.number(force.find { |sq,_,_| sq }&.first) || 0 }
      {map:board.map,seed:seed,starts:starts,deposits:board.deposits,board:board,sides:sides,public_seats:seats}
    end

    # Only skirmishes grant preparation time. At four simulation ticks per
    # game second these cutoffs all correspond to five seconds of play.
    OPENING_TICKS={0.5=>10,1=>20,2=>40,4=>80}.freeze
    def skirmish(name, seats, seed: 1, speed: 1)
      cutoff=OPENING_TICKS.fetch(speed) { raise ArgumentError,'invalid battle speed' }
      if OriginalLayouts::SEATS.key?(name.to_s)
        return original(name,seats,seed:seed).merge(opening_ticks:cutoff)
      end
      raise ArgumentError unless NAMES.include?(name) && seats.is_a?(Integer) && seats.between?(2, 8)
      raise ArgumentError unless seed.is_a?(Integer) && seed.between?(0, 2**31 - 1)
      side = 15
      last = side - 1
      mid = last / 2
      ring = [[0,0],[mid,0],[last,0],[last,mid],[last,last],[mid,last],[0,last],[0,mid]]
      pos = case seats
      when 2 then [0,4]
      when 3 then [0,3,6]
      when 4 then [0,2,4,6]
      when 5 then [0,2,3,5,6]
      when 6 then [0,1,3,4,5,7]
      when 7 then [0,1,2,3,4,5,6]
      when 8 then (0..7).to_a
      end
      starts = pos.map { |p| x,y = ring[p]; y*side+x }
      types = Array.new(side*side,:plain)
      side.times do |y|
        side.times do |x|
          s = y*side+x
          if name == :riverlands && (x == mid || y == mid)
            along = x == mid ? y : x
            types[s] = ((along-mid).abs <= 1 || [0,3,last-3,last].include?(along)) ? :bridge : :river
          elsif name == :highlands && [3,last-3].include?(x) && [3,last-3].include?(y)
            types[s] = :mountain
          elsif name == :highlands && ((x-mid).abs==3 && y==mid || (y-mid).abs==3 && x==mid)
            types[s] = :pass
          elsif name == :riverlands && (x-mid).abs==1 && (y-mid).abs==3
            types[s] = :marsh
          elsif (x-mid).abs == (y-mid).abs && (x-mid).abs.between?(2,5)
            types[s] = :forest
          end
        end
      end
      starts.each { |s| types[s] = :plain }
      paths = []
      side.times do |y|
        side.times do |x|
          s = y*side+x
          paths << [s,s+1] if x < last
          paths << [s,s+side] if y < last
        end
      end
      land = Terrain.new(side,side,types:types,passages:paths)
      stock = {}
      gold = 150 + Random.new(seed).rand(41)
      starts.each { |s| stock[s] = [gold, gold] }
      [[mid,mid],[3,mid-1],[mid+1,3],[last-3,mid+1],[mid-1,last-3]].each do |x,y|
        s = y*side+x
        stock[s] = [gold*2,gold] if land.occupiable?(s,:land)
      end
      {map:land,seed:seed,starts:starts,deposits:stock,opening_ticks:cutoff,objective: ->(w,_) {
        sides=(0...w.seats).filter_map { |i| w.team_for(i) unless w.map_condition?(i,'no_building_left',[]) }.uniq
        sides.empty? ? :draw : (sides.first if sides.one?)
      }}
    end
  end
end
