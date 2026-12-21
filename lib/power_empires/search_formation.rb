# frozen_string_literal: true
module GameRoomPowerEmpires
  module SearchFormation
    private
    def prepare_search_ranks(op,units)
      op[:pace]=units.map { |u| own_stride(u) }.min
      op[:slots]={}
      units.group_by { |u| search_role(u) }.each do |role,rows|
        rows.sort_by(&:id).each_with_index { |u,i| op[:slots][u.id]=[role,i,rows.size] }
      end
    end
    def search_role(u)
      return 2 if World::WORKERS.include?(u.kind) || %i[priest catapult boat air_transport].include?(u.kind)
      @weapons[u.kind]&.max.to_i<@two_metres ? 0 : 1
    end
    def search_point(op,u)
      role,index,count=op[:slots].fetch(u.id)
      dx,dy=op[:direction]
      # Reverse the march direction on retreat: melee remains facing the
      # enemy, behind the withdrawing ranged and support ranks.
      front=(1-role)*metres(1.5)
      front=-front if op[:phase]==:retreat
      side=((index%9)-[count-1,8].min/2.0)*metres(0.5)
      depth=(index/9)*metres(0.5)
      Terrain.point((dx*(front-depth)-dy*side).round,(dy*(front-depth)+dx*side).round)
    end
    def search_assembled?(op,units)
      units.all? do |u|
        next false unless u.sector==op[:goal]
        x,y=u.plot.divmod(101); xx,yy=search_point(op,u).divmod(101)
        (x-xx)**2+(y-yy)**2<=metres(0.7)**2
      end
    end
    def search_work(u)
      op=@searches&.[](@search_members&.[](u.id))
      return set_order(u,nil) unless op
      return if op[:phase]==:waiting
      if op[:phase]==:fight
        move(u,op[:combat_sector]) if u.sector!=op[:combat_sector]
        return
      end
      if u.sector!=op[:goal]
        return if search_rank_waits?(op,u)
        move(u,op[:goal])
      else
        walk_to(u,search_point(op,u),metres(0.5))
      end
    end

    # One projection pass per group/tick, not an all-pairs scan per soldier.
    # A marching rear rank cannot overtake the rank shielding it. On retreat
    # the priority reverses, leaving melee closest to the pursuers.
    def search_rank_waits?(op,u)
      return false unless %i[march retreat].include?(op[:phase])
      if op[:projection_tick]!=@tick
        ranks={}; positions={}
        dx,dy=op[:direction]
        op[:ids].each do |id|
          v=@entities[id]; next unless v
          x,y=v.plot.divmod(101)
          p=(v.sector%map.width*100+x)*dx+(v.sector/map.width*100+y)*dy
          rank=search_role(v); rank=2-rank if op[:phase]==:retreat
          positions[id]=[rank,p]
          ranks[rank]=[ranks.fetch(rank,p),p].min
        end
        op[:projection_tick]=@tick; op[:projections]=positions; op[:rank_min]=ranks
      end
      rank,point=op[:projections].fetch(u.id)
      # Allow room to traverse a narrow crossing and turn, but not a whole
      # sector of separation from the slow or blocked part of the group.
      return true if point>op[:rank_min].values.min+metres(6)
      ahead=op[:rank_min].select { |r,_| r<rank }.values.min
      ahead && point>=ahead-metres(0.7)
    end
    def search_fighting?(u)
      @searches&.dig(@search_members&.[](u.id),:phase)==:fight
    end
    def search_stride(u)
      op=@searches&.[](@search_members&.[](u.id))
      op && op[:phase]!=:fight ? op[:pace] : nil
    end
  end
end
