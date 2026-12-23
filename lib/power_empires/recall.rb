# frozen_string_literal: true

module GameRoomPowerEmpires
  module Recall
    private

    def recall_troops(caster,seat,target,point,radius,object=nil)
      return legacy_recall_troops(caster,seat,target,point,radius) if @legacy_magic_rules
      return false if caster.sector==target
      nearby=[]
      if object
        u=@entities[object]
        return false unless recall_transport?(u,seat,target)
        nearby<<[0,u.unit_number,u.id,u]
      else
        around_point(target,point,radius) do |s,dist|
          @sites[s].each_value do |u|
            d2=dist.call(u.plot)
            next unless d2<=radius**2 && u.seat==seat && World::TROOPS.key?(u.kind) &&
              u.sector!=caster.sector && !u.aboard && !@passengers[u.id]&.any?
            nearby<<[d2,u.unit_number,u.id,u]
          end
        end
      end
      remaining=MagicRules.recall_limit(map.width,caster.sector,target)
      landing={}; moved=false
      nearby.sort_by { |row| row.first(3) }.each do |_,_,_,u|
        weight=[u.places,1].max
        next if !object && weight>remaining
        med=u.medium
        where=caster.sector
        unless map.occupiable?(where,med)
          where=map.adjacent(where).find { |s| map.occupiable?(s,med) } if med==:water
          next unless where && map.occupiable?(where,med)
        end
        at=(landing[[where,med]] ||= free_landings(where,med)).shift
        next unless at
        cancel_boarding(u)
        reposition(u,where,at)
        set_order(u,nil)
        remaining-=weight
        moved=true
      end
      moved
    end

    def recall_transport?(u,seat,target)
      u && u.seat==seat && u.sector==target && !u.aboard &&
        World::TROOPS.key?(u.kind) && World::TRANSPORT.key?(u.kind) && @passengers[u.id]&.any?
    end
  end
end
