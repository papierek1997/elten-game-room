# frozen_string_literal: true
module GameRoomPowerEmpires
  # A separate, non-playing owner preserves participant identity and allied
  # observation. Map-authored neutral armies are never marked abandoned.
  module Abandonment
    def abandoned?(u); !!(u && @abandoned&.key?(u.id)); end

    private
    def add_abandoned_side(from)
      seat=@seats; @seats+=1
      team=17+from
      @teams=(@teams+[team]).freeze
      @friends[team]=[seat]
      %i[vision origins detection].each { |name| instance_variable_get("@#{name}")[team]=Hash.new(0) }
      %i[explored charted_deposits intelligence passage_memory dragon_views air_scouts].each { |name| instance_variable_get("@#{name}")[team]={} }
      %i[owned number_pools depots labs order_details researching cast_at named_groups
        forbidden notice_groups army_alerts depleted_announced].each { |name| instance_variable_get("@#{name}") << {} }
      @known << @known[from].dup
      @standing << Hash.new(0)
      %i[roster_versions group_revision surviving last_seq].each { |name| instance_variable_get("@#{name}") << 0 }
      @roster_indexes << nil; @eliminated << false; @observing << false
      @scores << Array.new(8,0); @events << []; @sound_frames << Cues::Frame.new
      @landings << {} if @landings
      # Created lazily at the first combat tick with the seat count of that time.
      @offensive_alerts << {} if @offensive_alerts
      @economies << Production.new(gold:0,wood:0,capacity:0,occupied:0)
      observe_producer(@economies.last,seat)
      (@abandoned_teams||={})[team]=seat
      seat
    end

    def abandon_side(seat)
      neutral=add_abandoned_side(seat)
      @abandoned||={}; @desertions||={}; @abandoned_garrisons||={}
      units=@owned[seat].values
      units.select(&:unfinished).each { |u| kill(u,cancelled:true,silent:true) }
      units.select { |u| @entities.key?(u.id) && World::BUILDINGS.key?(u.kind) }.each do |building|
        finish_transport(building,:unload,building.sector,nil) if @passengers[building.id]&.any?
        @abandoned_garrisons[building.id]=true if @passengers[building.id]&.any?
      end
      units.each do |u|
        next unless @entities.key?(u.id)
        convert_entity(u,neutral,acquisition:false) unless u.seat==neutral
        @abandoned[u.id]=true
        u.auto_gather=u.auto_repair=false
        set_order(u,World::TROOPS.key?(u.kind) ? [:hold] : nil)
        if World::BUILDINGS.key?(u.kind)
          @economies[neutral].destroy(u.id)
          @depots[neutral].delete(u.id)
        end
      end
      roots=units.select { |u| @entities.key?(u.id) && World::TROOPS.key?(u.kind) && !u.aboard }.sort_by(&:id)
      roots.each_with_index { |u,i| @desertions[u.id]=@tick+240*(i*5/roots.size+1) }
      # Passengers of a vehicle leave with it; a blocked building garrison
      # still has a deadline, even when the map cannot offer a landing cell.
      @abandoned_garrisons.each_key do |id|
        @passengers[id]&.each_key { |uid| @desertions[uid]=@tick+1200 }
      end
      @healers.delete_if { |id,_| @abandoned.key?(id) }
      units.each { |u| refresh_rune(u) if u.kind==:rune_circle }
    end

    def advance_abandonment
      return unless @abandoned
      @abandoned_retaliation&.delete_if { |_,until_tick| until_tick<=@tick }
      if (@tick%4).zero?
        @abandoned_garrisons.delete_if do |id,_|
          u=@entities[id]
          finish_transport(u,:unload,u.sector,nil) if u && @passengers[id]&.any?
          !u || !@passengers[id]&.any?
        end
      end
      @desertions.keys.each do |id|
        next unless @desertions[id]<=@tick
        u=@entities[id]
        retire_abandoned_unit(u) if u && abandoned?(u)
        @desertions.delete(id)
      end
    end

    def retire_abandoned_unit(u)
      @passengers[u.id]&.keys&.each { |id| retire_abandoned_unit(@entities.fetch(id)) }
      kill(u,cancelled:true,silent:true)
    end

    def forget_abandonment(u)
      @abandoned&.delete(u.id)
      @desertions&.delete(u.id)
      @abandoned_garrisons&.delete(u.id)
      @healers[u.id]=u if u.kind==:priest && @entities.key?(u.id)
    end

    def abandoned_inactive?(u)
      abandoned?(u) && (World::BUILDINGS.key?(u.kind) || u.aboard ||
        !@abandoned_retaliation&.keys&.any? { |owner,s,_| owner==u.seat && s==u.sector })
    end

    def abandoned_target_ignored?(v,team,focus)
      if (owner=@abandoned_teams&.[](team))
        return !([v.sector]+map.adjacent(v.sector)).any? { |s|
          @abandoned_retaliation&.key?([owner,s,@teams[v.seat]]) }
      end
      abandoned?(v) && !focus && !@abandoned_retaliation&.key?([v.seat,v.sector,team])
    end

    def provoke_abandoned(v,attacker)
      provoke_abandoned_by(v,attacker.seat)
    end

    def provoke_abandoned_by(v,seat)
      return unless abandoned?(v)
      return if allied?(v.seat,seat)
      (@abandoned_retaliation||={})[[v.seat,v.sector,@teams[seat]]]=@tick+40
    end
  end
end
