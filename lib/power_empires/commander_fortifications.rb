# frozen_string_literal: true
module GameRoomPowerEmpires
  module CommanderFortifications
    private
    def ordinary_forts(turn)
      turn.units.select { |u| CommanderDevelopment::FORTIFICATIONS.include?(u[1]) }
    end

    def plan_fortifications(turn)
      @fortification_plan=nil
      return if turn.orcs || !turn.base || turn.workers.size<3 || turn.saving ||
        turn.isolated || turn.sea_plan || turn.tick<(@pace&.first || 0)
      return if turn.economy[:gold]<40 || turn.economy[:wood]<30
      forts=ordinary_forts(turn)
      return if forts.any? { |u| u[4] || u[5]&.first==:upgrade }
      return if upgrade_fortification(turn,forts)
      return if forts.size>={easy:3,normal:5,hard:8}.fetch(@level) || turn.development_build
      # Use known settlements and supply depots, never a hidden enemy spawn.
      stores=turn.units.select { |u| !u[4] && @seat.tree.list(u[1],'storable_resource_types').any? }.map { |u| u[2] }.uniq
      sites=stores.select { |s| turn.visible.include?(s) && turn.island.key?(s) && !@enemy.key?(s) }
      site=sites.min_by { |s| [@enemy.keys.map { |e| distance(s,e) }.min || 1000,forts.count { |u| u[2]==s },s] }
      return unless site && @enemy.keys.any? { |s| distance(s,site)<=3 }
      local=forts.select { |u| u[2]==site }
      kind=if local.none? { |u| %i[watchpost guard cannon_tower].include?(u[1]) }
        :watchpost
      elsif local.none? { |u| %i[gate massive_gate].include?(u[1]) }
        :gate
      else
        :earthwork
      end
      return unless @seat.can_build?(kind,site)
      point=nil
      if kind!=:watchpost
        point=Array(@seat.survey(site)[:wall_exits]).min_by { |s| [@enemy.keys.map { |e| distance(s,e) }.min || 1000,s] }
        return unless point
      end
      turn.development_build=kind
      @fortification_plan=[kind,site,point]
    end

    def upgrade_fortification(turn,forts)
      edges=@seat.barrier_exits
      forts.sort_by { |u| [@seat.unit_number(u[0]),u[0]] }.each do |u|
        target=case u[1]
        when :watchpost then @enemy.values.any? { |e| e[2] } ? :guard :
          (forts.count { |f| f[1]==:guard }>1 ? :cannon_tower : :guard)
        when :earthwork then :wall
        when :wall then :massive_wall
        when :gate then :massive_gate
        end
        next unless target && turn.tech[:upgrades].fetch(u[1],[]).include?(target) && u[5].nil?
        if target==:wall
          edge=edges[u[0]]
          next unless edge && @chart.travelled_avoiding(:land,edge[0],[],edge:edge).key?(edge[1])
        end
        g,w=TechTree.upgrade_cost(u[1],target)
        next if turn.economy[:gold]<g+24 || turn.economy[:wood]<w+16
        # Recheck cost and prerequisites through the normal production path.
        return true if @seat.order(:upgrade,[u[0]],target)==:ok
      end
      false
    end

    # With no gold left to earn, nobody will replace the army. Its last
    # soldiers win nothing behind walls that no enemy approaches.
    def release_garrisons(turn,forts)
      manned=turn.units.filter_map { |u| u[5][1] if u[5]&.first==:aboard }.uniq
      forts.each { |fort| @seat.order(:unload,[fort[0]],nil) if manned.include?(fort[0]) }
    end

    def staff_fortifications(turn)
      @garrison_orders={}
      return unless @level==:hard
      forts=ordinary_forts(turn).reject { |u| u[4] }
      return release_garrisons(turn,forts) if @strategy>=15 && turn.exhausted && !turn.home_threat
      return if forts.empty?
      troops=turn.units.select do |u|
        field_unit?(u) && %i[archer dark_archer skeleton infantry rider grunt].include?(u[1]) && !@scouts.key?(u[0])
      end
      occupied=Hash.new(0)
      turn.units.each do |u|
        occupied[u[5][1]]+=World::VOLUME.fetch(u[1],1) if %i[aboard embark].include?(u[5]&.first)
      end
      forts.sort_by { |u| [@enemy.keys.map { |e| distance(u[2],e) }.min || 1000,@seat.unit_number(u[0]),u[0]] }.each do |fort|
        room=World::TRANSPORT.fetch(fort[1],0)-occupied[fort[0]]
        next unless room.positive?
        reach=@chart.travelled(:land,fort[2])
        candidates=troops.select { |u| reach.key?(u[2]) }.
          sort_by { |u| [%i[archer dark_archer skeleton].include?(u[1]) ? 0 : 1,reach[u[2]],@seat.unit_number(u[0]),u[0]] }
        candidates.each do |u|
          volume=World::VOLUME.fetch(u[1])
          next if volume>room
          if @seat.order(:embark,[u[0]],fort[0])==:ok
            @garrison_orders[u[0]]=true
            troops.delete(u)
            room-=volume
          end
        end
      end
    end
  end
end
