# frozen_string_literal: true
require_relative '../game_room_localization'

module GameRoomPowerEmpires
  # Inspection, command selection and listening position are independent.
  # Only use_target can issue an order, and it checks the indicated object
  # again: the next item in a changed list is never a substitute target.
  module FieldNavigation
    using GameRoomLocalization::Translations

    def follow_frame(audible:true)
      if @audible_ticks
        tick=@seat.summary[:tick]
        @soundscape&.signal(:target,0.1) if audible && tick!=@sound_tick
        @sound_tick=tick
      end
      if @bell
        minute=@seat.summary[:tick].to_i/240
        @soundscape&.signal(:target) if audible && minute>@bell_minute.to_i
        @bell_minute=minute
      end
      return unless @following && audible
      stamp=[@seat.summary[:tick],(@seat.revision if @seat.respond_to?(:revision))]
      return if @follow_stamp==stamp
      @follow_stamp=stamp
      update_ears if @immersed
      return if choosing_destination? || !map_in_focus?
      row=group_head
      unless row
        if !@seat.respond_to?(:roster_complete?) || @seat.roster_complete?
          stop_follow
          @say_automatically.call(_('Stopped following.'))
        end
        return
      end
      @following=row[0]
      point=@seat.owned_point(row[0])
      return if @view.sector==row[2] && (!@detail || in_detail?(point))
      @target=@view.object=nil
      locate_row(row)
      speak_location(automatic:true)
    end

    private
    def choosing_destination?
      @chosen_order && @chosen_order.first!=:unavailable_plan && !targetless_order?(@chosen_order)
    end
    def locate_row(row)
      clear_map_intent if @view.sector!=row[2]
      @view.goto(row[2])
      point=@seat.owned_point(row[0])
      if @detail && point
        @detail=Terrain.offset(point).map { |v| (v*3).round.clamp(-1,1) }
      end
      update_detail
      sync_grid
    end
    # The cursor follows the unit closest to the objective. Only in
    # first person are the ears actually on the first selected unit.
    def update_ears
      anchor=@view.selection.first if @immersed
      @ear_sector=anchor && anchor[2]
      return unless @soundscape
      # Zoom orders aim at a third's centre; SoundRTS places the ears one
      # eighth of the way in from its southern edge (map Y increases south).
      point=Terrain.point((@detail[0]*100.0/3).round,(@detail[1]*100.0/3+12.5).round) if @detail
      @soundscape.listener_point=anchor ? @seat.owned_point(anchor[0]) : point
    end
    def group_head
      selected=@view.selection
      rows=selected.select { |r| World::TROOPS.key?(r[1]) }
      return selected.first if rows.empty?
      return rows.first if rows.size<2 || !@seat.respond_to?(:distance_to_goal)
      rows.min_by { |r| @seat.distance_to_goal(r[0]) || Float::INFINITY }
    end
    def inspect_plans
      types=@view.selection.map { |r| r[1] }.uniq
      return @say.call(_('Select workers, troops or a building first.')) if types.empty?
      options=types.flat_map { |k| @seat.tree&.plans(k) || [] }.uniq
      return @say.call(_('No orders of this kind are available here.')) if options.empty?
      i=@choose.call(_('Costs and requirements'),options.map { |o| label(o[1]) })
      return unless i.is_a?(Integer) && i.between?(0,options.size-1)
      @say.call(plan_details(options[i],unavailable:false))
    end
    def plan_details(plan,unavailable:true)
      op,kind,_,required=plan
      if unavailable
        provided=@seat.roster.reject { |r| r[4] }.flat_map { |r| @seat.tree.classes(r[1]) }+@seat.technologies[:known]
        required=required.reject { |k| provided.include?(k) }
      end
      words=[label(kind)+'.',*plan_cost_details(plan)]
      words.insert(1,_('A mage or priest must remain in this sector during construction.')) if kind==:rune_circle
      if unavailable
        upgrading=op==:train && @view.selection.any? { |r| r[5]&.first==:upgrade }
        words.insert(1,upgrading ? _('Recruitment is unavailable during the building upgrade.') : _('Not available now.'))
      end
      if unavailable && op==:build && required.empty? && @view.inspect_sector[:visibility]==:visible
        info=@view.inspect_sector
        edge=@seat.tree.property(kind,'is_buildable_on_exits_only')=='1'
        words.insert(2,_('There is no space to build here.')) if edge ? Array(info[:wall_exits]).empty? : info[:plots].to_i.zero?
      end
      unless required.empty?
        requirements=_('Requires: %{items}.') % {items:required.map { |k| label(k) }.join(', ')}
        words.insert(unavailable ? 2 : words.size,requirements)
      end
      words << _('Unavailable in this scenario.') if Array(@seat.technologies[:forbidden]).include?(kind)
      words.join(' ')
    end
    def plan_cost_details(plan,compact:false)
      gold,wood,food,stone=plan[2]
      if compact
        return [
          (_('Gold %{count}') % {count:gold} if gold.to_i.positive?),
          (_('Timber %{count}') % {count:wood} if wood.to_i.positive?),
          (_('Stone %{count}') % {count:stone} if stone.to_i.positive?),
          (_('Housing %{count}') % {count:food} if food.to_i.positive?)
        ].compact
      end
      words=[_('Gold: %{gold}. Timber: %{wood}.') % {gold:gold,wood:wood}]
      words << (_('Stone: %{count}.') % {count:stone}) if stone.to_i.positive?
      words << (_('Housing needed: %{count}.') % {count:food}) if food.to_i.positive?
      words
    end
    def map_in_focus?
      !defined?($activecontrols) || $activecontrols.to_a.empty? || $activecontrols.to_a.last.equal?(@grid)
    end
    def stop_follow
      return unless @following || @immersed
      @immersed=nil
      @soundscape.immersed=false if @soundscape.respond_to?(:immersed=)
      @soundscape.heading=0 if @bearing && @soundscape
      @bearing=nil
      @following=nil
      @follow_stamp=nil
      update_detail
    end
    def toggle_follow
      if @following
        stop_follow
        return @say.call(_('Stopped following.'))
      end
      row=group_head
      return @say.call(_('Select a unit to follow.')) unless row
      @follow_stamp=nil
      @following=row[0]
      locate_row(row) unless choosing_destination?
      @say.call(_('Following %{unit}.') % {unit:unit_line(row)})
    end

    def browse_landmark(kind,step)
      stop_follow
      from=@view.sector
      dest=@seat.find_sector(from,kind,step)
      land_at(dest) unless dest==:pending
    end
    def land_at(dest)
      return @say.call(_('No matching sector.')) if dest.nil?
      stop_follow
      @target=@view.object=@detail=nil
      update_detail
      @view.goto(dest)
      sync_grid
      speak_location
    end

    def map_object_owner(row)
      return _('Abandoned object:') if row[9]==true
      @seat.allied?(row[2]) ? _('Friendly') : _('Enemy')
    end
    def objects_here(useful:false)
      s=@view.sector
      v=@view.inspect_sector
      items=[]
      if v[:visibility]==:remembered
        append_shores(items,s,v)
        return [] if items.empty?
        return rank_sector_objects(items,[],s,{},{})
      end
      return [] unless v[:visibility]==:visible
      objects=@seat.respond_to?(:objects) ? @seat.objects(s) : []
      own=@view.available.select { |r| r[2]==s }.to_h { |r| [r[0],r] }
      objects.each do |row|
        case row[0]
        when 0
          _,id,side,kind,point,damaged,site,number=row
          name=kind==:dragon ? dragon_label(row[11]) : label(kind)
          txt=[map_object_owner(row),name,number].compact
          txt<<_('Wings folded') if row[10]
          txt<<sector_direction(point) if point
          txt << object_health_text(row) if damaged==1
          items<<[[:entity,id,side,kind],txt.join(' ')]
        when 1
          _,point,i,q=row
          items<<[[:node,i,point],[[_('Gold deposit: %{count}.'),_('Timber: %{count}.'),_('Stone: %{count}.')][i] % {count:q},plot_location(point)].join(' ')]
        when 2
          items<<[[:plot,row[1]],[label(:meadow),plot_location(row[1])].join(' ')]
        end
      end
      tiles,items=items.partition { |id,_| id[0]==:plot }
      Array(v[:deposits]).each_with_index do |n,i|
        next if objects.any? { |r| r[0]==1 && r[2]==i }
        items << [[:deposit,i],[_('Gold deposit: %{count}.'),_('Timber: %{count}.'),_('Stone: %{count}.')][i] % {count:n}] if n.positive?
      end
      items.concat(tiles)
      if v[:plots].to_i.positive? && objects.none? { |r| r[0]==2 }
        items << [[:plots],_('Free building plots: %{count}.') % {count:v[:plots]}]
      end
      own.values.sort_by(&:first).each do |r|
        words=unit_line(r,on_map:true)
        if World::BUILDINGS.key?(r[1]) && r[3]<display_maximum_health(r)
          percent=(r[3]*10/display_maximum_health(r)).floor.clamp(0,9)*10
          words+='. '+health_band_text(percent)
        end
        items << [[:own,r[0]],words]
      end
      represented=objects.filter_map { |r| [r[2],r[3]] if r[0]==0 }.to_h { |k| [k,true] }
      (v[:counts] || {}).sort_by { |(side,type),_| [side,type.to_s] }.each do |(side,type),n|
        next if side==@seat.number || represented[[side,type]]
        items << [[:army,side,type],_('%{side}: %{unit}, %{count}.') % {side:@seat.allied?(side) ? _('Friendly') : _('Enemy'),unit:label(type),count:n}]
      end
      append_sector_passages(items,s,v)
      damaged=objects.filter_map { |r| r[1] if r[0]==0 && (r[5]==1 || r[6]==1) }.to_h { |id| [id,true] }
      if useful
        items.select! do |(t,id),_|
          case t
          when :node,:deposit,:plots,:plot,:exit,:shore then true
          when :entity then damaged.key?(id)
          when :own
            r=own.fetch(id)
            r[4] || @view.repair_target?(r)
          end
        end
      end
      rank_sector_objects(items, objects, s, damaged, own)
    end
    def health_band_text(percent)
      percent.zero? ? _('Health below 10%.') : _('Health %{percent}%%.') % {percent:percent}
    end
    def object_health_text(row)
      row[8].is_a?(Integer) ? health_band_text(row[8]) : _('Damaged')
    end
    def rank_sector_objects(items, objects, s, damaged, own)
      points=objects.filter_map { |r| [r[1],r[4]] if r[0]==0 }.to_h
      selected=@view.selection.to_h { |r| [r[0],true] } if @immersed
      ex,ey=@soundscape&.listener_point ? Terrain.offset(@soundscape.listener_point) : [0,0.375]
      direction=(@bearing || 0)*Math::PI/4 if @immersed
      ranked=items.each_with_index.filter_map do |(id,words),i|
        t,a=id
        p=case t
        when :entity then points[a]
        when :exit,:shore
          dx=a%@seat.width-s%@seat.width;dy=a/@seat.width-s/@seat.width
          Terrain.point((dx<=>0)*48,(dy<=>0)*48)
        else @seat.target_point(s,id)
        end
        x,y=p ? Terrain.offset(p) : [0.0,0.0]
        next if @detail && (!p || (x*3).round.clamp(-1,1)!=@detail[0] || (y*3).round.clamp(-1,1)!=@detail[1])
        dx,dy=x-ex,y-ey
        if @immersed
          next if t==:own && selected[a]
          next if (dx*Math.sin(direction)-dy*Math.cos(direction)) <= -0.08715574*Math.hypot(dx,dy) && (!dx.zero? || !dy.zero?)
        end
        rank=if @chosen_order&.first==:build
          {plot:0,plots:0,exit:0.5}.fetch(t,10)
        elsif t==:entity && !@seat.allied?(id[2]) || t==:army && !@seat.allied?(a)
          0.5
        elsif [:deposit,:node].include?(t)
          1+a/100.0
        elsif t==:entity && damaged[a] || t==:own && (r=own[a]) && (r[4] || World::BUILDINGS.key?(r[1]) && r[3]<World::BUILDINGS[r[1]][3])
          2
        else
          {plot:3,plots:3,exit:4,shore:4}.fetch(t,10)
        end
        [rank,dx*dx+dy*dy,i,id,words]
      end
      ranked.sort_by! { |rank,d,i,_,_| [rank,d,i] }
      ranked.map! { |_,_,_,id,words| [id,words] }
    end

    def append_sector_passages(items,sector,view)
      Array(view[:exits]).each do |to,kind,open|
        place=@grid.coordinate_label(to%@seat.width,to/@seat.width)
        text=if !open then _('Passage to %{place} is blocked.')
          elsif kind==:bridge then _('Bridge to %{place}')
          elsif [:portal,:teleport].include?(kind) then _('Portal to %{place}')
          else _('Passage to %{place}') end
        words=[text % {place:place}]
        unless %i[portal teleport].include?(kind)
          dx,dy=exit_direction(sector,to,Array(view[:wrap_only_exits]).include?(to))
          words<<detail_name([dx,dy])
          words<<label(:earthwork) if own_earthwork?(sector,to,dx,dy)
        end
        words[0]=words.first.delete_suffix('.') if words.size>1
        items << [[:exit,to],words.join(', ')]
      end
      append_shores(items,sector,view)
    end

    def append_shores(items,sector,view)
      Array(view[:shores]).each do |to|
        p=edge_point(sector,to)
        items<<[[:shore,to],_('Shore: %{direction}, towards %{place}') % {
          direction:plot_location(p),place:@grid.coordinate_label(to%@seat.width,to/@seat.width)}]
      end
    end

    def plot_location(p)
      x,y=Terrain.offset(p)
      vertical=y.abs<0.16 ? nil : (y<0 ? _('North') : _('South'))
      horizontal=x.abs<0.16 ? nil : (x<0 ? _('West') : _('East'))
      vertical || horizontal ? [vertical,horizontal].compact.join(' ') : _('Centre')
    end

    def exit_direction(from,to,wrapped)
      dx=to%@seat.width-from%@seat.width
      dy=to/@seat.width-from/@seat.width
      dx=-dx if dx.abs>1 || wrapped && @seat.width==2
      dy=-dy if dy.abs>1 || wrapped && @seat.height==2
      [dx<=>0,dy<=>0]
    end

    def own_earthwork?(from,to,dx,dy)
      @seat.roster.any? do |id,kind,s,_,site|
        next false if kind!=:earthwork || site || (s!=from && s!=to)
        scale=s==from ? 49 : -49
        @seat.owned_point(id)==Terrain.point(dx*scale,dy*scale)
      end
    end
    def edge_point(s,to)
      Terrain.point((to%@seat.width-s%@seat.width)*48,(to/@seat.width-s/@seat.width)*48)
    end
    def browse_object(step,useful:false)
      survey=@view.inspect_sector
      if survey[:visibility]==:loading
        @pending_object=[@view.sector,step,useful]
        return
      end
      list=objects_here(useful:useful)
      if list.empty?
        @target=@view.object=nil
        empty=survey[:visibility]==:visible && !survey[:partial] && !useful
        return @say.call(empty ? _('There are no objects here.') : _('No objects in sight here.'))
      end
      idx=list.index { |id,_| @target==[@view.sector,id] }
      id,words=list[idx ? (idx+step)%list.size : (step.positive? ? 0 : -1)]
      @target=@view.object=[@view.sector,id]
      if @soundscape
        if [:exit,:shore].include?(id.first)
          dx=id[1]%@seat.width-@view.sector%@seat.width
          dy=id[1]/@seat.width-@view.sector/@seat.width
          point=Terrain.point(dx*48,dy*48) if dx.abs+dy.abs==1
        else
          point=@seat.target_point(@view.sector,id)
        end
        @soundscape.mark_target(point) if point
      end
      @say.call(words)
    end
    def use_target(flags=0)
      return @say.call(_('Select workers, troops or a building first.')) if @view.selection.empty?
      s=@view.sector
      if @target && (@target[0]!=s || !objects_here.any? { |pair| pair.first==@target[1] })
        clear_map_intent
        return @say.call(_('That object is no longer here.'))
      end
      id=@target&.last
      args=case id&.first
      when nil then @view.aim ? [1,@view.aim] : [0]
      when :entity,:own then [2,id[1]]
      when :deposit,:node then [3,*id.drop(1)]
      when :exit then [4,id[1]]
      when :shore then [6,id[1]]
      when :plot then [5,id[1]]
      when :plots then [5,@seat.target_point(s,id)]
      end
      return @say.call(_('That object is no longer here.')) unless args && args.all? { |n| n.is_a?(Integer) }
      origin=order_origin
      result=@view.default_order([s,flags,*args])
      @chosen_order=nil
      speak_order_result(result,flags,origin,@view.confirmed_orders) unless result==:queued
    end
  end
end
