# frozen_string_literal: true

module GameRoomPowerEmpires
  module DragonSight
    private

    # Reach is measured from the flying dragon to a point, including its
    # position inside the sector. Use scaled integers even on custom maps.
    SIGHT_METRES=[0,0,18,24].freeze
    DETECTION_METRES=[0,0,7,18].freeze

    def prepare_dragon_sight
      @dragon_views=@teams.uniq.to_h { |team| [team,{}] }
      @dragon_coverage={}
      @dragon_ranges=SIGHT_METRES.each_with_index.map do |r,stage|
        [(r*100)**2,(DETECTION_METRES[stage]*100)**2,(r.to_f/map.sector_width).floor+1]
      end
    end

    # An index of only the sectors touched by each circle. Moving one dragon
    # never scans the army. Units entering a circle are tested at query time.
    def update_dragon_sight(u)
      return if u.wings_folded || u.aboard || u.dragon_stage<2
      team=@teams[u.seat]
      views=@dragon_views.fetch(team)
      previous=@dragon_coverage[u.id] || {}
      current={}
      radius2,detect2,span=@dragon_ranges.fetch(u.dragon_stage)
      side=map.sector_width
      y,x=u.sector.divmod(map.width)
      px,py=u.plot.divmod(101)
      (-span..span).each do |dy|
        cy=(py-dy*100)*side
        gap_y=cy-cy.clamp(0,100*side)
        next if gap_y*gap_y>radius2
        (-span..span).each do |dx|
          near=map.locate(x+dx,y+dy)
          next unless near
          cx=(px-dx*100)*side
          gap_x=cx-cx.clamp(0,100*side)
          next if gap_x*gap_x+gap_y*gap_y>radius2
          @explored[team][near]=true
          next if u.dragon_stage<3 && map.types[near]==:cave
          (views[near]||={})[u.id]=[cx,cy,radius2,detect2]
          previous.delete(near)
          current[near]=true
        end
      end
      remove_dragon_views(team,u.id,previous)
      @dragon_coverage[u.id]=current
    end

    def clear_dragon_sight(u)
      cells=@dragon_coverage.delete(u.id)
      remove_dragon_views(@teams[u.seat],u.id,cells) if cells
    end

    def remove_dragon_views(team,id,cells)
      views=@dragon_views.fetch(team)
      cells.each_key do |s|
        sources=views.fetch(s)
        if sources.one?
          # Keep the departing circle until the last visible contacts have
          # been saved, otherwise fog could disclose the rest of the army.
          remember_sector(team,s) unless @vision[team].key?(s)
          views.delete(s)
        else
          sources.delete(id)
        end
      end
    end

    def point_in_sight?(team,s,point,hidden=false)
      hidden=false if hidden==:submarine && @destroyer_sonar&.dig(team,s).to_i.positive?
      hidden=false if hidden && (@detection[team][s].positive? || detected_by_aircraft?(team,s,point,hidden))
      return true if !hidden && @vision[team].key?(s)
      sources=@dragon_views[team][s]
      return false unless sources && point
      px=point.div(101)*map.sector_width
      py=(point%101)*map.sector_width
      sources.each_value do |cx,cy,reach,detect|
        dx=cx-px; dy=cy-py
        return true if dx*dx+dy*dy<=(hidden ? detect : reach)
      end
      false
    end

    def partial_sight?(seat,s)
      team=@teams[seat]
      !@vision[team].key?(s) && @dragon_views[team].key?(s)
    end

    def visible_plots(seat,s,omniscient=false)
      plots=@free_plots[s]
      return plots if omniscient || !partial_sight?(seat,s)
      plots.select { |p| point_in_sight?(@teams[seat],s,p) }
    end

    def visible_nodes(seat,s,omniscient=false)
      nodes=@resource_nodes && @resource_nodes[s]
      return nodes if !nodes || omniscient || !partial_sight?(seat,s)
      nodes.select { |_,_,p| point_in_sight?(@teams[seat],s,p) }
    end

    def visible_stock(seat,s,omniscient=false)
      return (@stock[s] || Array.new(@materials,0)).dup if omniscient || !partial_sight?(seat,s)
      stock=Array.new(@materials,0)
      if @resource_nodes
        visible_nodes(seat,s).each { |mat,q,_| stock[mat]+=q }
      elsif @stock[s] && point_in_sight?(@teams[seat],s,Terrain::CENTER)
        stock=@stock[s].dup
      end
      stock
    end
  end
end
