# frozen_string_literal: true
require_relative 'map_project'
require_relative 'storage'

module GameRoomPowerEmpires
  # The editor and the shipped maps share geometry, numbering, plots and
  # the production simulation. A preview owns all of its mutable state.
  class ProjectBoard < OriginalBoard
    attr_reader :materials,:entry_claims
    def initialize(project)
      project.validate!
      d=project.data
      @id=project.mission? ? 'editor/mission' : 'editor'
      @width,@height=project.width,project.height
      @materials=d['stone'] ? 3 : 2
      @min,@max,@limit,@timer=d['minimum'],project.players.size,d['limit'],1
      @ints={'square_width'=>d['metres'],'nb_meadows_by_square'=>0}
      @groups=COLLECTIONS.to_h { |key| [key,[]] }
      @surface,@speed,@cover,@deposit_specs,@edge_specs={},{},{},[],[]
      @players=project.players.map do |p|
        force=[]
        force.concat([[coordinate(p['start']),'hall',1],[coordinate(p['start']),'worker',3]]) if p['base']
        [p['stock'].first(@materials),force,[]]
      end
      @neutrals=Array.new(d['neutrals']) { [Array.new(@materials,0),[],[]] }
      project.cells.each_with_index do |c,s|
        name=coordinate(s)
        @surface[name]=c['type'].to_sym
        @speed[name]=c['speed'].dup if c['speed']
        @cover[name]=c['cover'].dup if c['cover']
        @groups['high_grounds'] << name if c['high']
        @groups['additional_meadows'].concat(Array.new(c['plots'],name))
        c['nodes'].each { |kind,amount| @deposit_specs << [name,kind,amount] }
        @edge_specs << [true,c['east'].to_sym,[name]] if c['east']
        @edge_specs << [false,c['north'].to_sym,[name]] if c['north']
        c['army'].each do |owner,kind,n,hp,to,info|
          side=owner>0 ? @players.fetch(owner-1) : @neutrals.fetch(-owner)
          side[1] << [name,kind,n,hp,to,info]
        end
      end
      # Empty armies have no world seat. The number in the editor and
      # reports must stay stable even when the preview uses fewer players.
      @entry_claims={}
      rules=project.entry_claims.to_h { |owner,s,*rule| [owner,[s,*rule]] }
      @neutrals=@neutrals.each_with_index.each_with_object([]) do |(side,i),active|
        next if side[1].empty?
        if rules.key?(-i)
          sector,*rule=rules[-i]
          (@entry_claims[sector] ||= []) << [active.size,i+1,*rule]
        end
        active << side
      end
      if project.mission? && d['goal']
        @players.first[2].concat([[['has_entered',coordinate(d['goal'])],['victory']],
                                   [['no_unit_left'],['defeat']]])
      end
      make_geography(design:project.cells)
    end
  end

  class MapProject
    def issues(count=players.size)
      result=[]
      starts={}
      forces={}
      cells.each_with_index do |cell,s|
        result << [:deposit,s,nil] if cell['nodes'].any? && !supports_plots?(s)
        cell['army'].each do |owner,type,_,_|
          next if owner>count
          forces[owner]=true
          result << [:terrain,s,owner,type.to_sym] unless allows_kind?(s,type.to_sym)
        end
      end
      players.first(count).each_with_index do |p,i|
        s=p['start']
        if s.nil?
          result << [:missing,nil,i+1]
          next
        end
        result << [:taken,s,i+1] if starts[s]
        starts[s]=true
        result << [:terrain,s,i+1,:hall] if p['base'] && !allows_kind?(s,:hall)
        result << [:empty,s,i+1] unless p['base'] || forces[i+1]
      end
      entry_claims.each do |owner,s,mode,value|
        unless forces[owner]
          result << [:empty_army,s,owner]
          next
        end
        if mode=='building'
          result << [:claim_target,s,owner] unless claim_targets(owner).any? { |_,row| row.dig(5,'key')==value }
        elsif mode&.start_with?('troops_','buildings_')
          total=claim_totals(owner)[mode.start_with?('troops_') ? 0 : 1]
          result << [:claim_count,s,owner] if total.zero? || mode.end_with?('_count') && value>total
        end
        result << [:terrain,s,owner] if (cells[s]['mask']&7).zero?
      end
      result << [:goal,nil,1] if mission? && !@data['goal']
      result.uniq
    end

    def mission_warnings(world)
      start,goal=players.first['start'],@data['goal']
      return [[:goal_reached,goal,1,nil]] if cells[goal]['army'].any? { |row| row[0]==1 } || goal==start && players.first['base']
      return [] if world.map.routes_to(start,:land,world.team_for(0))&.last&.[](goal)
      [[:closed_goal,goal,1,nil]]
    end
    private :mission_warnings

    # Advisory only. Use the same initial passage and garrison state as the
    # playtest. A deliberate island, siege or resource race remains playable.
    def route_warnings(count=players.size)
      return [] unless issues(count).empty?
      world=build_world(count:count)
      return mission_warnings(world) if mission?
      starts=players.first(count).map { |player| player['start'] }
      resources=Array.new(@data['stone'] ? 3 : 2) { [] }
      cells.each_with_index do |cell,s|
        cell['nodes'].each { |type,_| resources[type] << s }
      end
      # Mobile units alone are not a settlement: that side loses at once.
      findings=(0...count).select { |i| world.settlement_lost?(i) }.map { |i| [:no_settlement,starts[i],i+1,nil] }
      routes=starts.each_with_index.map do |start,i|
        distances=world.map.routes_to(start,:land,world.team_for(i))&.last || []
        if starts.none? { |s| s!=start && distances[s] }
          findings << [:isolated,start,i+1,nil]
        end
        resources.each_with_index do |sectors,type|
          findings << [:resource,start,i+1,type] unless sectors.any? { |s| distances[s] }
        end
        distances
      end
      entry_claims.each do |owner,s,*_|
        steps=routes.map { |distances| distances[s] }
        if steps.compact.empty?
          findings << [:closed_claim,s,owner,nil]
        elsif steps.uniq.size>1
          findings << [:unequal,s,owner,steps]
        end
      end
      findings
    end

    def preview(count:players.size,speed:1)
      raise Invalid unless int?(count,@data['minimum'],players.size) && issues(count).empty?
      build_world(count:count,speed:speed)
    end

    # Used on unfinished maps too. No clock or controllers are started here.
    def build_world(count:players.size,speed:1)
      b=ProjectBoard.new(self)
      sides=b.players.first(count)+b.neutrals
      starts=players.first(count).map { |p| p['start'] || 0 } + b.neutrals.map { |s| b.number(s[1].first[0]) }
      World.new(map:b.map,board:b,starts:starts,deposits:b.deposits,sides:sides,public_seats:count,
        seed:1,opening_ticks:mission? ? 0 : Scenarios::OPENING_TICKS.fetch(speed))
    end
  end

  class ProjectLibrary
    FILE='power-empires-map-projects.json'
    def initialize(program,account)
      raise ArgumentError,'missing map designer login' unless account.is_a?(String) && !account.strip.empty?
      @program,@account=program,account.downcase
    end
    def projects
      rows(Storage.read(@program,FILE))
    end
    def save(project)
      project.validate!
      data=JSON.parse(JSON.generate(project.data))
      doc=Storage.update(@program,FILE) do |root|
        list=rows(root)
        list[data['name']]=data
        root[@account]=list
      end
      raise IOError unless rows(doc)[data['name']]==data
      true
    end
    def open(name)
      MapProject.new(JSON.parse(JSON.generate(projects.fetch(name))))
    end
    private
    def rows(root)
      raise IOError unless Hash===root && Hash===(list=root.fetch(@account,{}))
      list
    end
  end
end
