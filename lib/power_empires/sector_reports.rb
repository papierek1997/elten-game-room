# frozen_string_literal: true

module GameRoomPowerEmpires
  # Reports use shared vision, never the referee's hidden roster. State is
  # bounded by seats and map sectors; raid histories retain only three starts.
  module SectorReports
    SECTOR_QUIET=60
    RAID_WINDOW=240
    RAID_REMINDER=120
    RAID_GAP=32

    private
    def prepare_sector_reports
      @sector_dirty={}
      @sector_held=Array.new(@public_seats) { {} }
      @sector_battles=Array.new(@public_seats) { {} }
      @sector_raids=Array.new(@public_seats) { {} }
    end

    # Called before movement/combat. Contested presence preserves the last
    # peaceful situation, so the first casualty cannot change who defended.
    def remember_sector_presence
      @sector_dirty.each_key do |sector|
        @public_seats.times do |seat|
          # An unseen square can never be held. Avoid inspecting a whole
          # marching army on behalf of every commander outside its sight.
          unless visible?(seat,sector)
            @sector_held[seat].delete(sector)
            next
          end
          friendly,enemy=sector_presence(seat,sector)
          if !friendly
            @sector_held[seat].delete(sector)
          elsif !enemy
            @sector_held[seat][sector]=true
          end
        end
      end
      @sector_dirty.clear
    end

    def sector_presence(seat,sector,troops:false)
      friendly=false; enemy=false
      @sites[sector].each_value do |unit|
        if allied?(seat,unit.seat)
          friendly=true if !unit.aboard && (!troops || World::TROOPS.key?(unit.kind))
        elsif !enemy && !abandoned?(unit) && perceived?(seat,unit)
          enemy=true
        end
        break if friendly && enemy
      end
      [friendly,enemy]
    end

    def sector_battle(seat,sector)
      @sector_battles[seat][sector] ||= {
        counts:{}, total:{}, reported:@tick, defended:!!@sector_held[seat][sector], incoming:false, last:@tick}
    end

    # Aggregate exchanges before calling this: one wave may hit many allied
    # owners, and a hundred arrows must not count as separate raids.
    def record_sector_exchange(attacker,origin,defender,target,incoming:true)
      return if allied?(attacker,defender)
      note_battle
      @public_seats.times do |seat|
        next unless allied?(seat,attacker) || allied?(seat,defender)
        next if @withdrawn[seat] || @eliminated[seat]
        [origin,target].uniq.each do |sector|
          next unless visible?(seat,sector)
          sector_battle(seat,sector)[:last]=@tick
        end
        if incoming && allied?(seat,defender) && visible?(seat,target)
          sector_battle(seat,target)[:incoming]=true
          record_sector_raid(seat,target)
        end
      end
    end

    def record_sector_raid(seat,sector)
      raid=(@sector_raids[seat][sector] ||= {last:nil,starts:[],warned:nil})
      raid[:starts].reject! { |tick| @tick-tick>RAID_WINDOW }
      if !raid[:last] || @tick-raid[:last]>RAID_GAP
        raid[:starts]<<@tick
        raid[:starts].shift if raid[:starts].size>3
      end
      raid[:last]=@tick
      return unless raid[:starts].size==3 && (!raid[:warned] || @tick-raid[:warned]>=RAID_REMINDER)
      raid[:warned]=@tick
      notice(seat,:sector_harassed,sector,nil)
    end

    def record_neutralization(unit,by)
      return if by.nil? || unit.aboard || allied?(by,unit.seat)
      @public_seats.times do |seat|
        next unless allied?(seat,by) && !@withdrawn[seat] && !@eliminated[seat]
        next unless visible?(seat,unit.sector) && perceived?(seat,unit)
        battle=sector_battle(seat,unit.sector)
        battle[:last]=@tick
        battle[:counts][unit.kind]=battle[:counts].fetch(unit.kind,0)+1
        battle[:total][unit.kind]=battle[:total].fetch(unit.kind,0)+1
      end
    end

    def report_secured_sectors
      @sector_battles.each_with_index do |sectors,seat|
        sectors.delete_if do |sector,battle|
          next true if @withdrawn[seat] || @eliminated[seat] || !visible?(seat,sector)
          # Shooting passing workers is not repelling an attack. Keep useful
          # minute progress, without repeatedly claiming our held sector anew.
          if battle[:defended] && !battle[:incoming]
            if @tick-battle[:reported]>=RAID_WINDOW && !battle[:counts].empty?
              notice(seat,:sector_progress,sector,battle[:counts].to_a)
              battle[:counts].clear
              battle[:reported]=@tick
            end
            next @tick-battle[:last]>=RAID_WINDOW
          end
          if @tick-battle[:last]<SECTOR_QUIET
            if @tick-battle[:reported]>=RAID_WINDOW && !battle[:counts].empty?
              notice(seat,:sector_progress,sector,battle[:counts].to_a)
              battle[:counts].clear
              battle[:reported]=@tick
            end
            next false
          end
          present,enemy=sector_presence(seat,sector,troops:true)
          next false unless present && !enemy
          raid=@sector_raids[seat][sector]
          harassed=battle[:defended] && raid && raid[:warned] && raid[:starts].count { |tick| @tick-tick<=RAID_WINDOW }==3
          unless harassed || battle[:total].empty?
            notice(seat,battle[:defended] ? :sector_defended : :sector_secured,sector,battle[:total].to_a)
          end
          if harassed
            if @tick-battle[:reported]>=RAID_WINDOW && !battle[:counts].empty?
              notice(seat,:sector_progress,sector,battle[:counts].to_a)
              battle[:counts].clear
              battle[:reported]=@tick
            end
            next false
          end
          true
        end
      end
    end
  end
end
