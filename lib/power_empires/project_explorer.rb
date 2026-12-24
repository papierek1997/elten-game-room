# frozen_string_literal: true
require_relative 'project_board'

module GameRoomPowerEmpires
  # Query the same medium, passage and team rules as path finding. A direct
  # step is not a request for a detour around a closed edge.
  class ProjectExplorer
    attr_reader :kinds,:seat
    # A second exploration profile only. Saves and starting armies still
    # refer to the same dragon type, which begins in flight.
    def self.profiles(project)
      kinds=project.available_kinds
      kinds.include?(:dragon) ? kinds+[:walking_dragon] : kinds
    end
    def self.medium(kind)
      kind==:walking_dragon ? :land : World::TROOPS.fetch(kind).last
    end
    def initialize(project,kinds,seat:0)
      raise MapProject::Invalid unless (0...project.players.size).cover?(seat) &&
        kinds.any? && (kinds-ProjectExplorer.profiles(project)).empty?
      @project,@seat,@kinds=project,seat,kinds.uniq.freeze
      @world=project.build_world
      @map=@world.map
    end

    def pace(s)
      units=@kinds-[:walking_dragon]
      speeds=[]
      speeds<<@world.sector_pace(@seat,s,units) unless units.empty?
      speeds<<Movement.walking_dragon_speed(@map,s) if @kinds.include?(:walking_dragon)
      speeds.min.round(2)
    end
    def excluded(s)
      @kinds.find { |k| !@map.occupiable?(s,ProjectExplorer.medium(k)) }
    end
    def step(s,direction)
      origin,key,dest,wrap=@project.edges(s).fetch(direction)
      return [nil,:edge] if wrap && (!@project.cells[origin][key] || !@kinds.all? { |k| ProjectExplorer.medium(k)==:land })
      kind=excluded(dest)
      return [nil,:terrain,kind] if kind
      if @kinds.any? { |k| ProjectExplorer.medium(k)==:land }
        return [nil,:closed] unless @project.cells[origin][key] && @map.crossing(s,dest)
        return [nil,:forest] if @map.types[s]==:dense_forest && @map.types[dest]==:dense_forest
        return [nil,:barrier] unless @map.passable?(s,dest,@world.team_for(@seat))
      end
      [dest]
    end
  end
end
