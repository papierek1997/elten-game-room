# frozen_string_literal: true
module GameRoomPowerEmpires
  module BuildingUpgradePause
    private
    def upgrade_activity(unit,paused:false)
      kind,time=(paused ? @paused_upgrades : @upgrades).fetch(unit.id)
      source=World::BUILDINGS[unit.kind] || Training::UNITS.fetch(unit.kind)
      dest=World::BUILDINGS[kind] || Training::UNITS.fetch(kind)
      column=World::BUILDINGS.key?(kind) ? 2 : 3
      total=[dest[column]-source[column],1].max
      remaining=paused ? time : time-@tick
      [paused ? :paused_upgrade : :upgrade,kind,((total-remaining)*100/total).clamp(0,100)]
    end

    def upgrade_pause_order(action,units,target)
      return :invalid unless target.nil?
      return :selection unless units.one? && World::BUILDINGS.key?(units.first.kind)
      u=units.first
      bank=@economies[u.seat]
      if action==:pause_upgrade
        job=@upgrades.delete(u.id)
        return :unavailable unless job
        @paused_upgrades[u.id]=[job.first,job.last-@tick]
        end_progress(u.id,:upgrade)
        bank.hold_upgrade(u.id,false)
      else
        return :unavailable unless @paused_upgrades.key?(u.id) && !@resume_upgrades.key?(u.id)
        @resume_upgrades[u.id]=true
        bank.hold_upgrade(u.id,true)
        resume_building_upgrade(u) unless bank.busy?(u.id)
      end
      :ok
    end

    def resume_building_upgrade(u)
      kind,remaining=@paused_upgrades.delete(u.id)
      @resume_upgrades.delete(u.id)
      @upgrades[u.id]=[kind,@tick+remaining]
      total=[World::BUILDINGS.fetch(kind)[2]-World::BUILDINGS.fetch(u.kind)[2],1].max
      resume_progress(u.id,:upgrade,total,remaining)
    end

    def advance_resumed_upgrades
      @resume_upgrades.keys.each do |id|
        u=@entities.fetch(id)
        resume_building_upgrade(u) unless @economies[u.seat].busy?(id)
      end
    end

    def forget_upgrade(id)
      @paused_upgrades.delete(id)
      @resume_upgrades.delete(id)
      end_progress(id,:upgrade) if @upgrades.delete(id)
    end
  end
end
