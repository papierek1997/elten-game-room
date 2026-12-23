# frozen_string_literal: true
require 'json'
require_relative 'world'
require_relative 'scenarios'

module GameRoomPowerEmpires
  # Editable, versioned data only. Coordinates have the same orientation as
  # the original boards. Edges belong to the southern or western endpoint.
  class MapProject
    class Invalid < ArgumentError; end
    class BlockedPassage < Invalid; end
    MAX_UNITS=4096
    MAX_HISTORY=24
    LAND=(World::TROOPS.keys-[:peon,:grunt]).freeze
    STRUCTURES=(World::BUILDINGS.keys-[:great_hall,:pig_farm,:orc_barracks]).freeze
    BARRIERS=STRUCTURES.select { |k| TechTree.for.property(k,'is_buildable_on_exits_only')=='1' }.map(&:to_s).freeze
    CROSSINGS=%w[bridge ford].freeze
    OPEN_WATER=%w[river lake sea ocean].freeze
    DEFENCES=(BARRIERS.map(&:to_sym)+%i[watchpost guard cannon_tower]).freeze
    attr_reader :data

    def self.mask(type)
      return 1 if type.to_sym==:cave
      return 5 if type.to_sym==:ford
      4 | (Terrain::LAND.include?(type.to_sym) ? 1 : 0) | (Terrain::WET.include?(type.to_sym) ? 2 : 0)
    end

    def self.build(name:,width:10,height:10,metres:12,players:2,minimum:2,limit:80,
                   terrain:'plain',plots:4,paths:true,stone:false,author:'',mission:false)
      raise Invalid unless (1..26).cover?(width) && (1..64).cover?(height) && (1..8).cover?(players)
      players=minimum=1 if mission
      cells=Array.new(width*height) do |s|
        {'type'=>terrain,'plots'=>plots,'nodes'=>[],'mask'=>mask(terrain),'high'=>false,
         'army'=>[],'east'=>(paths && s%width<width-1 ? 'path' : nil),
         'north'=>(paths && s>=width ? 'path' : nil)}
      end
      new({'version'=>1,'name'=>name,'author'=>author,'width'=>width,'height'=>height,
        'metres'=>metres,'limit'=>limit,'minimum'=>minimum,'stone'=>stone,'cells'=>cells,
        'players'=>Array.new(players) { {'start'=>nil,'base'=>false,'stock'=>[20,18,0]} },
        'goal'=>nil,'neutrals'=>1})
    end

    def self.template(id,name:,author:'')
      raise Invalid unless OriginalLayouts::SEATS.key?(id)
      b=OriginalBoard.new(id,rng:Random.new(1))
      m=b.map
      project=build(name:name,author:author,width:m.width,height:m.height,metres:m.sector_width,
        players:[8,b.max].min,minimum:b.min,limit:b.limit,paths:false,stone:b.materials==3)
      project.change do
        project.cells.each_with_index do |c,s|
          c['type']=m.types[s].to_s
          c['plots']=m.plots[s].size
          c['nodes']=b.objects[s].filter_map { |kind,q,_| [kind,q] if Integer===kind }
          c['high']=m.height_at(s)>0
          c['mask']=Terrain::MEDIA.each_with_index.sum { |k,i| m.occupiable?(s,k) ? 1<<i : 0 }
          c['speed']=[m.speed(s,:land),m.speed(s,:air)]
          c['cover']=[m.cover(s,:land),m.cover(s,:air)]
        end
        b.exits.each do |a,z,kind,wrapped|
          key=a/m.width==z/m.width ? 'east' : 'north'
          project.cells[a][key]=kind.to_s
        end
        project.data['neutrals']=[b.neutrals.size,1].max
        selected=b.players.first(project.players.size)
        (selected+b.neutrals).each_with_index do |(stock,entries,_events),i|
          owner=i<selected.size ? i+1 : selected.size-i
          if owner>0
            info=project.players[i]
            info['stock']=[stock[0]||0,stock[1]||0,b.materials==3 ? stock[2].to_i : 0]
            info['start']=b.number(entries.find { |r| r[0] }&.first)
          end
          entries.each do |sq,word,n|
            type=TechTree.kind(word)
            next unless sq && (LAND.include?(type) || STRUCTURES.include?(type))
            project.cells.fetch(b.number(sq))['army'] << [owner,type.to_s,n,100]
          end
        end
      end
      new(project.data)
    end

    def initialize(data)
      @data=data
      @undo,@redo=[],[]
      validate!
      # Older editor saves could have building plots on water and navigable
      # fords. Keep explicitly placed forces and resources for review.
      cells.each_with_index do |c,s|
        next unless OPEN_WATER.include?(c['type']) || CROSSINGS.include?(c['type'])
        c['mask']=(c['mask']&4) | (MapProject.mask(c['type'])&3)
        set_meadow_count(s,0) if c['plots']>0
      end
    rescue KeyError,TypeError,NoMethodError,ArgumentError,IndexError
      raise Invalid
    end

    def width; @data['width']; end
    def height; @data['height']; end
    def cells; @data['cells']; end
    def players; @data['players']; end
    def mission?; players.size==1; end
    def coordinate(s); (65+s%width).chr+(height-s/width).to_s; end
    def sector?(s); s.is_a?(Integer) && s.between?(0,width*height-1); end
    def area(a,b)
      lx,hx=[a%width,b%width].minmax
      ly,hy=[a/width,b/width].minmax
      (ly..hy).flat_map { |y| (lx..hx).map { |x| y*width+x } }
    end

    def change
      before=JSON.generate(@data)
      yield
      validate!
      return false if JSON.generate(@data)==before
      @undo.shift if @undo.size>=MAX_HISTORY
      @undo << before
      @redo.clear
      true
    rescue StandardError
      @data=JSON.parse(before) if before
      raise
    end

    def restore(redoing=false)
      from,to=redoing ? [@redo,@undo] : [@undo,@redo]
      return false if from.empty?
      to << JSON.generate(@data)
      @data=JSON.parse(from.pop)
      true
    end

    # A sector uses the normal circular layout until the first targeted
    # deletion. Keep deposits first, just as on the playable board.
    def feature_points(s,count=nil)
      c=cells.fetch(s)
      return c['points'] if count.nil? && c['points']
      points=[]
      count ||= c['nodes'].size+c['plots']
      OriginalBoard.each_feature_point(width,height,@data['metres']*1000,s,count) { |_,point| points << point }
      points
    end

    def delete_meadow(s,number)
      c=cells.fetch(s)
      raise Invalid unless int?(number,1,c['plots'])
      c['points'] ||= feature_points(s)
      c['points'].delete_at(c['nodes'].size+number-1)
      c['plots']-=1
      c.delete('points') if c['plots'].zero? && c['nodes'].empty?
    end

    def set_meadow_count(s,count)
      c=cells.fetch(s)
      raise Invalid unless int?(count,0,64) && (count.zero? || supports_plots?(s))
      if c['points']
        diff=count-c['plots']
        diff>0 ? add_positions(s,c['points'].size,diff) : c['points'].pop(-diff)
      end
      c['plots']=count
      c.delete('points') if count.zero? && c['nodes'].empty?
    end

    def add_deposit(s,node)
      raise Invalid unless supports_plots?(s)
      c=cells.fetch(s)
      add_positions(s,c['nodes'].size,1) if c['points']
      c['nodes'] << node.dup
    end

    def remove_deposits(s,index=0,count=nil)
      c=cells.fetch(s)
      count ||= c['nodes'].size
      c['points']&.slice!(index,count)
      c['nodes'].slice!(index,count)
    end

    # Fill an empty position before inventing another layout. Existing
    # coordinates are not moved by adding a meadow or a deposit.
    def add_positions(s,index,count)
      points=cells[s]['points']
      available=feature_points(s,points.size+count).uniq-points
      raise Invalid if available.size<count
      points.insert(index,*available.first(count))
    end
    private :add_positions

    def supports_plots?(s)
      c=cells.fetch(s)
      (c['mask']&1)!=0 && !CROSSINGS.include?(c['type'])
    end

    def allows_kind?(s,kind)
      c=cells.fetch(s)
      if World::BUILDINGS.key?(kind)
        return false if (c['mask']&1).zero?
        return !CROSSINGS.include?(c['type']) || DEFENCES.include?(kind)
      end
      medium=World::TROOPS.fetch(kind).last
      (c['mask'] & (1<<Terrain::MEDIA.index(medium)))!=0
    end

    def shore_edges(s)
      c=cells.fetch(s)
      return [] if c['high']
      edges(s).each_with_index.filter_map do |(_,_,dest,wrap),direction|
        next if wrap
        other=cells[dest]
        [dest,direction] if !other['high'] && Terrain.shore_pair?(c['mask'],other['mask'])
      end
    end

    def set_terrain(s,type)
      cell=cells.fetch(s)
      cell['type']=type
      cell['mask']=MapProject.mask(type)
      set_meadow_count(s,0) unless supports_plots?(s)
      cell.delete('speed')
      cell.delete('cover')
    end

    # Wrapped exits on a copied board are retained. Empty outside edges
    # never silently connect opposite sides of a new map.
    def edges(s)
      x=s%width
      right=s+(x==width-1 ? 1-width : 1)
      left=s+(x.zero? ? width-1 : -1)
      up=(s-width)%cells.size
      down=(s+width)%cells.size
      [[s,'north',up,s<width],[s,'east',right,x==width-1],
       [down,'north',down,down<width],[left,'east',left,x.zero?]]
    end

    def passages(s)
      edges(s).map do |origin,key,dest,wrap|
        next if (cells[s]['mask'] & cells[dest]['mask'] & 1).zero?
        cells[origin][key]
      end
    end

    def barrier_choices(s,except:nil)
      used=cells.each_with_index.flat_map do |cell,i|
        cell['army'].filter_map { |row| [i,row[4]].minmax if row[4] && !row.equal?(except) }
      end
      edges(s).map { |_,_,dest,_| dest }.zip(passages(s)).filter_map do |dest,path|
        dest if path && !used.include?([s,dest].minmax)
      end.uniq
    end

    def available_kinds
      @data['stone'] ? LAND : LAND-[:stone_golem]
    end

    def garrison_kinds(type)
      fort=type.to_sym
      return [] unless STRUCTURES.include?(fort) && World::TRANSPORT.key?(fort)
      available_kinds.select do |k|
        World::TROOPS.fetch(k).last==:land && MagicRules.accepts?(fort,k) &&
          MagicRules.passenger_volume(fort,k).between?(1,World::TRANSPORT.fetch(fort))
      end
    end

    def garrison(row); row.dig(5,'posts') || []; end

    def used_posts(row)
      garrison(row).sum { |type,n,_| n*MagicRules.passenger_volume(row[1].to_sym,type.to_sym) }
    end

    # A row can initially describe several identical empty towers. Split
    # only the chosen instance, preserving plot order and the other towers.
    def single_building(s,row,ordinal)
      rows=cells.fetch(s)['army']
      i=rows.index { |r| r.equal?(row) }
      raise Invalid unless i && STRUCTURES.include?(row[1].to_sym) && int?(ordinal,1,row[2])
      return row if row[2]==1
      parts=[ordinal-1,1,row[2]-ordinal].filter_map { |n| row.dup.tap { |r| r[2]=n } if n>0 }
      rows[i,1]=parts
      parts[ordinal==1 ? 0 : 1]
    end

    def post_units(s,row,ordinal,kind,count,health,source:nil)
      rows=cells.fetch(s)['army']
      raise Invalid unless garrison_kinds(row[1]).include?(kind) && int?(count,1,MAX_UNITS)
      if source
        raise Invalid unless rows.any? { |r| r.equal?(source) } && source[0]==row[0] &&
          source[1]==kind.to_s && source[2]>=count
        health=source[3]
        source[2]-=count
        rows.delete_if { |r| r.equal?(source) } if source[2].zero?
      end
      fort=single_building(s,row,ordinal)
      info=(fort[5]||={})
      (info['posts']||=[]) << [kind.to_s,count,health]
      fort
    end

    def release_posts(s,row,index,count)
      groups=garrison(row)
      kind,total,health=groups.fetch(index)
      raise Invalid unless int?(count,1,total)
      cells.fetch(s)['army'] << [row.first,kind,count,health]
      count==total ? groups.delete_at(index) : groups[index][1]-=count
      row[5].delete('posts') if groups.empty?
    end

    def start_here(owner,s,base)
      player=players.fetch(owner-1)
      player['start'],player['base']=s,base
    end

    # Owner zero is neutral army 1, -1 is army 2, and so on. Store IDs
    # rather than offsets into the nonempty sides of a particular preview.
    def entry_claims; @data.fetch('entry_claims',[]); end

    def claim_totals(owner)
      units=buildings=0
      cells.each do |c|
        c['army'].each do |row|
          next unless row[0]==owner
          if STRUCTURES.include?(row[1].to_sym)
            buildings+=row[2]
            units+=garrison(row).sum { |_,n,_| n }
          else
            units+=row[2]
          end
        end
      end
      [units,buildings]
    end

    def claim_targets(owner)
      targets=[]
      cells.each_with_index do |c,s|
        c['army'].each do |row|
          targets << [s,row] if row[0]==owner && STRUCTURES.include?(row[1].to_sym)
        end
      end
      targets
    end

    def mark_claim_target(s,row,ordinal)
      one=single_building(s,row,ordinal)
      info=(one[5]||={})
      # Never reuse the key of a deleted objective still in the rule list.
      info['key'] ||= begin
        keys=entry_claims.filter_map { |_,_,type,id| id if type=='building' }
        cells.each { |c| c['army'].each { |r| keys << r[5]['key'] if r.dig(5,'key') } }
        used=keys.to_h { |id| [id,true] }
        id=1
        id+=1 while used[id]
        id
      end
    end

    def claim_on_entry(owner,sector,mode=nil,value=nil)
      previous=entry_claims.assoc(owner)
      if previous && previous[2]=='building' && !(sector && mode=='building' && value==previous[3])
        cells.each do |c|
          c['army'].each do |r|
            next unless r.dig(5,'key')==previous[3]
            r[5].delete('key')
            r.pop if r[5].empty?
          end
        end
      end
      rows=entry_claims.reject { |row| row[0]==owner }
      rows << (mode ? [owner,sector,mode,value] : [owner,sector]) if sector
      if rows.empty?
        @data.delete('entry_claims')
      else
        @data['entry_claims']=rows.sort.reverse
      end
    end

    def validate!
      check=@data
      raise Invalid unless Hash===check && check['version']==1 &&
        [check['name'],check['author']].all? { |s| String===s && s.size<=80 && !s.match?(/[[:cntrl:]]/) } &&
        !check['name'].strip.empty? && int?(width,1,26) && int?(height,1,64) &&
        int?(check['metres'],6,40) && int?(check['limit'],1,10000) &&
        int?(check['neutrals'],1,48) && [true,false].include?(check['stone']) &&
        Array===players && players.size.between?(1,8) && int?(check['minimum'],mission? ? 1 : 2,players.size) &&
        (check['goal'].nil? || mission? && sector?(check['goal'])) &&
        Array===cells && cells.size==width*height
      rules=entry_claims
      raise Invalid unless Array===rules && rules.size<=(mission? ? 0 : check['neutrals']) &&
        rules.all? { |r| valid_claim?(r) } &&
        rules.map(&:first).uniq.size==rules.size
      count=0
      players.each do |p|
        raise Invalid unless Hash===p && [true,false].include?(p['base']) &&
          (sector?(p['start']) || p['start'].nil? && !p['base']) &&
          Array===p['stock'] && p['stock'].size==3 && p['stock'].all? { |q| int?(q,0,999999) }
        count+=4 if p['base']
      end
      allowed=(available_kinds+STRUCTURES).map(&:to_s)
      types=Terrain::TYPES.map(&:to_s)
      barriers={}
      targets={}
      cells.each_with_index do |c,sector|
        raise Invalid unless Hash===c && types.include?(c['type']) && int?(c['plots'],0,64) &&
          int?(c['mask'],0,7) && (c['type']!='cave' || c['mask']==1) && [true,false].include?(c['high']) &&
          [c['east'],c['north']].all? { |k| [nil,'path','bridge'].include?(k) } &&
          Array===c['nodes'] && c['nodes'].size<=64 && c['nodes'].all? { |v| Array===v && v.size==2 &&
            int?(v[0],0,check['stone'] ? 2 : 1) && int?(v[1],1,999999) } &&
          Array===c['army']
        if c.key?('points')
          points=c['points']
          raise Invalid unless Array===points && points.length==c['nodes'].size+c['plots'] &&
            points.all? { |point| int?(point,0,10200) } && points.uniq.size==points.size
        end
        %w[speed cover].each do |key|
          next unless c.key?(key)
          raise Invalid unless Array===c[key] && c[key].size==2 && c[key].all? { |v| int?(v,0,1000) }
        end
        c['army'].each do |row|
          raise Invalid unless Array===row && [4,5,6].include?(row.size)
          owner,type,n,hp,to=row
          if BARRIERS.include?(type)
            raise Invalid unless sector?(to) && n==1
            raise BlockedPassage unless edges(sector).each_with_index.any? { |(_,_,other,_),i| other==to && passages(sector)[i] }
            key=[sector,to].minmax
            raise Invalid if barriers[key]
            barriers[key]=true
          elsif to
            raise Invalid
          end
          raise Invalid unless int?(owner,1-check['neutrals'],players.size) && allowed.include?(type) &&
            int?(n,1,MAX_UNITS) && int?(hp,1,100)
          count+=validate_structure_info!(row,type,n,targets) if row.size==6
          count+=n
        end
      end
      raise Invalid if count>MAX_UNITS
      true
    end

    private
    # Checks the optional sixth field of a structure row (trigger key and
    # garrison posts). Returns how many garrisoned units it adds.
    def validate_structure_info!(row,type,n,targets)
      added=0
      info=row[5]
      raise Invalid unless Hash===info && (info.keys-%w[posts key]).empty? &&
        n==1 && STRUCTURES.include?(type.to_sym)
      if info.key?('key')
        id=info['key']
        raise Invalid unless int?(id,1,1_000_000) && !targets[id]
        targets[id]=true
      end
      if info.key?('posts')
        groups=info['posts']
        capacity=World::TRANSPORT[type.to_sym]
        raise Invalid unless capacity && Array===groups && groups.size<=capacity
        groups.each do |group|
          raise Invalid unless Array===group && group.size==3 && String===group[0] &&
            garrison_kinds(type).include?(group[0].to_sym) &&
            int?(group[1],1,capacity) && int?(group[2],1,100)
          added+=group[1]
        end
        raise Invalid if used_posts(row)>capacity
      end
      added
    end
    def valid_claim?(r)
      return false unless Array===r && int?(r[0],1-@data['neutrals'],0) && sector?(r[1])
      return true if r.size==2
      return false unless r.size==4
      case r[2]
      when 'hold' then int?(r[3],1,3600)
      when 'power' then int?(r[3],100,1000)
      when 'troops_percent','buildings_percent' then int?(r[3],1,100)
      when 'troops_count','buildings_count' then int?(r[3],1,MAX_UNITS)
      when 'building' then int?(r[3],1,1_000_000)
      else false
      end
    end

    def int?(v,a,b); Integer===v && v.between?(a,b); end
  end
end
