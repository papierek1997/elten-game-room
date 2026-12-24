# frozen_string_literal: true

module GameRoomPowerEmpires
  # The attachment belongs to the building identity, including through a
  # keep-to-castle upgrade. Only the original tower's weapon clock survives.
  module TowerAssembly
    LIMIT={keep:2,castle:4}.freeze
    WORK={guard:120,cannon_tower:160}.freeze
    PRICE=[2,2].freeze
    POSTS=4
    Job=Struct.new(:hall,:tower,:done,:crew)

    private

    def tower_status(u)
      weapons=@mounted[u.id]
      job=@assemblies[u.id] || @assembly_sources[u.id]
      return unless weapons || job
      [weapons.to_a.count { |t| t.kind==:guard },weapons.to_a.count { |t| t.kind==:cannon_tower },
        job && job.done*100/WORK.fetch(job.tower.kind),job&.crew&.size]
    end

    def capacity_of(u)
      return if @legacy_submarines && u.kind==:submarine
      return if @assembly_sources.key?(u.id)
      return @mounted[u.id].size*POSTS if @mounted.key?(u.id)
      World::TRANSPORT[u.kind]
    end

    def mounted_health(u)
      @mounted[u.id]&.sum { |t| World::BUILDINGS.fetch(t.kind)[3] } || 0
    end

    def start_assembly(seat,list,id)
      hall=list.first
      tower=@owned[seat][id]
      return :selection unless list.one? && LIMIT.key?(hall.kind) && !hall.unfinished &&
        tower && WORK.key?(tower.kind) && !tower.unfinished && hall.sector==tower.sector
      return :unavailable if @assemblies.key?(hall.id) || @assembly_sources.key?(id) ||
        @mounted[hall.id].to_a.size>=LIMIT[hall.kind] || @passengers[id]&.any? ||
        @upgrades.key?(id) || @paused_upgrades.key?(id) || @boarding&.key?(id)
      return :workers unless @sites[hall.sector].each_value.any? { |u| u.seat==seat && World::WORKERS.include?(u.kind) && !u.aboard }
      return :resources unless @economies[seat].spend(*PRICE)
      job=Job.new(hall,tower,0,[])
      @assemblies[hall.id]=@assembly_sources[id]=job
      assign_assembly_workers(job)
      :ok
    end

    def assign_assembly_workers(job)
      t=job.tower
      job.crew.select! do |u|
        @entities.key?(u.id) && u.order==[:attach_tower,t.id] && u.seat==t.seat && !u.aboard && u.sector==t.sector
      end
      return if job.crew.size>=2
      x,y=t.plot.divmod(101)
      eligible=@sites[t.sector].each_value.select do |u|
        World::WORKERS.include?(u.kind) && u.seat==t.seat && !u.aboard && !u.order && !@order_queues.key?(u.id)
      end
      eligible.min_by(2-job.crew.size) do |u|
        a,b=u.plot.divmod(101)
        [(a-x)**2+(b-y)**2,u.id]
      end.each do |u|
        set_order(u,[:attach_tower,t.id])
        job.crew<<u
      end
    end

    def stop_assembly(id)
      job=@assemblies[id] || @assembly_sources[id]
      return unless job
      @assemblies.delete(job.hall.id)
      @assembly_sources.delete(job.tower.id)
      job.crew.each do |u|
        set_order(u,nil) if @entities.key?(u.id) && u.order==[:attach_tower,job.tower.id]
      end
    end

    def advance_assemblies
      @assemblies.values.each do |job|
        t,h=job.tower,job.hall
        assign_assembly_workers(job)
        job.crew.each do |u|
          next if u.ready>@tick || @panic.key?(u.id)
          job.done+=1 if walk_to(u,t.plot,metres(1))
        end
        next if job.done<WORK.fetch(t.kind)
        stop_assembly(h.id)
        kill(t,cancelled:true,silent:true)
        h.hp+=t.hp
        t.plot=h.plot
        (@mounted[h.id]||=[])<<t
        @sector_dirty[h.sector]=true
        notice(h.seat,:tower_attached,h.sector,t.kind,h.plot)
      end
    end

    def each_combatant
      @entities.each_value { |u| yield u unless @assembly_sources.key?(u.id) }
      @mounted.each do |id,weapons|
        hall=@entities.fetch(id)
        next if abandoned_inactive?(hall)
        weapons.each do |gun|
          gun.seat=hall.seat
          yield gun
        end
      end
    end
  end
end
