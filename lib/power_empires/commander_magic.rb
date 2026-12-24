# frozen_string_literal: true
module GameRoomPowerEmpires
  module CommanderMagic
    private

    def available_keepers(turn)
      keepers=turn.units.select { |u| MagicRules::KEEPERS.include?(u[1]) }
      # Avoid tying up the entire source of a counterattack in passive
      # defence. Already assigned circles keep their existing occupants.
      if turn.air_blockade && turn.spell_route
        reserve=keepers.select { |u| u[1]==:mage && field_unit?(u) }.last(4)
        keepers-=reserve
      end
      keepers
    end

    def plan_magic_defence(turn)
      @magic_seen ||= @contact_counts.values.any? { |h| h.keys.any? { |k| %i[mage necromancer dark_archer gunship].include?(k) } }
      return unless @magic_seen && turn.base && !turn.orcs && turn.workers.size>=2
      return if turn.tick<{easy:1440,normal:480,hard:180}.fetch(@level)
      # Pay for prerequisites through the existing production reducer. No
      # special research, free keeper or bypass of the circle's supervision.
      if turn.base[1]==:hall
        if turn.tech[:upgrades].fetch(:hall,[]).include?(:keep) && turn.base[5]&.first!=:upgrade &&
            upgrade_affordable?(turn.economy,:hall,:keep)
          production(turn.base[0],nil)
          @seat.order(:upgrade,[turn.base[0]],:keep) unless @seat.factory(turn.base[0])[:training]
        end
        return
      end
      build=%i[temple tower].find { |k| !turn.kinds.key?(k) }
      return develop_magic_castle(turn) if build==:tower && @seat.tree.list(:tower,'requirements').include?(:castle) && !turn.kinds[:castle]
      if build
        turn.development_build||=build
        save_for_development(turn,[:build,build],World::BUILDINGS.fetch(build).first(2))
        return
      end
      if turn.tech[:available].include?(:magic_protection) && !turn.tech[:known].include?(:magic_protection)
        lab=turn.units.find { |u| u[1]==:temple && !u[4] && !u[5] }
        if lab
          if turn.economy[:gold]>=54
            @seat.order(:research,[lab[0]],:magic_protection)
          else
            save_for_development(turn,[:research,:magic_protection],[54,0])
          end
        end
      end
      @magic_site=turn.visible.select { |s| turn.island.key?(s) && mine_danger(s).zero? && @seat.survey(s)[:plots].to_i.positive? }.
        min_by { |s| [distance(s,turn.home),s] }
      limit={easy:1,normal:2,hard:4}.fetch(@level)
      circles=turn.units.select { |u| u[1]==:rune_circle }
      keepers=available_keepers(turn)
      if @magic_site && circles.size<limit && keepers.size>circles.size && @seat.can_build?(:rune_circle,@magic_site)
        turn.development_build||=:rune_circle
        save_for_development(turn,[:build,:rune_circle],World::BUILDINGS.fetch(:rune_circle).first(2))
      end
    end

    def develop_magic_castle(turn)
      unless turn.kinds[:stables]
        turn.development_build||=:stables
        return save_for_development(turn,[:build,:stables],World::BUILDINGS.fetch(:stables).first(2))
      end
      return unless turn.base[1]==:keep && turn.base[5]&.first!=:upgrade && turn.tech[:upgrades].fetch(:keep,[]).include?(:castle)
      cost=TechTree.upgrade_cost(:keep,:castle)
      return save_for_development(turn,[:upgrade,:castle],cost) unless upgrade_affordable?(turn.economy,:keep,:castle)
      production(turn.base[0],nil)
      @seat.order(:upgrade,[turn.base[0]],:castle) unless @seat.factory(turn.base[0])[:training]
    end

    def maintain_magic_defence(turn)
      return unless @magic_seen && turn.base && !turn.orcs && turn.tick>={easy:1440,normal:480,hard:180}.fetch(@level)
      circles=turn.units.select { |u| u[1]==:rune_circle }
      keepers=available_keepers(turn)
      limit={easy:1,normal:2,hard:4}.fetch(@level)
      priests=turn.units.count { |u| u[1]==:priest }
      lab=turn.units.find { |u| u[1]==:temple && !u[4] }
      if lab && @seat.can_train?(:priest) && priests<limit+1
        status=@seat.factory(lab[0])
        # One paid recruit at a time: do not fill ten queue slots every pass.
        @seat.order(:train_once,[lab[0]],:priest) if status[:recruitment].empty? && turn.available>=3 && !turn.saving
      end
      reserved={}
      circles.sort_by(&:first).each do |circle|
        occupant=keepers.find { |u| u[5]==[:aboard,circle[0]] || u[5]==[:embark,circle[0]] }
        next if occupant
        keeper=keepers.select { |u| field_unit?(u) && !reserved[u[0]] && !%i[cast embark].include?(u[5]&.first) }.
          min_by { |u| [distance(u[2],circle[2]),u[0]] }
        next unless keeper
        reserved[keeper[0]]=true
        if circle[4]
          @seat.order(:scout,[keeper[0]],circle[2]) unless keeper[5]==[:scout,circle[2]]
        else
          @seat.order(:embark,[keeper[0]],circle[0])
        end
      end
      # Prepare a keeper on the home square before commissioning the next
      # circle; presence during construction is a real requirement.
      if @magic_site && circles.size<limit && turn.kinds[:tower] && turn.kinds[:temple]
        keeper=keepers.find { |u| field_unit?(u) && !reserved[u[0]] && u[5]&.first!=:cast }
        if keeper
          reserved[keeper[0]]=true
          @seat.order(:scout,[keeper[0]],@magic_site) unless keeper[5]==[:scout,@magic_site]
        end
      end
      @shield_casts||={}
      @shield_casts.delete_if { |_sector,tick| tick+80<=turn.tick }
      keepers.select { |u| u[1]==:priest && field_unit?(u) && !reserved[u[0]] }.each do |priest|
        next if priest[5]&.first==:cast
        group=turn.army.select { |u| field_unit?(u) && @enemy.key?(u[2]) }
        target=group.min_by { |u| [distance(priest[2],u[2]),u[0]] }
        next unless target
        if turn.tech[:spells].include?(:magic_protection) && @seat.unit_mana(priest[0]).first>=100 && !@shield_casts.key?(target[2])
          point=@seat.owned_point(target[0])
          if @seat.order(:cast,[priest[0]],[:magic_protection,target[2],point])==:ok
            @shield_casts[target[2]]=turn.tick
          end
        elsif priest[2]!=target[2]
          @seat.order(:move,[priest[0]],target[2]) unless priest[5]==[:move,target[2]]
        end
      end
    end
  end
end
