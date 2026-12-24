# frozen_string_literal: true
module GameRoomPowerEmpires
  module FleetProjection
    EQUIPMENT=FleetRules::TECHNOLOGIES.keys.freeze
    DEPTHS=%i[submerged surfacing surfaced diving].freeze
    NEXT_DEPTHS=[nil,:surface,:submerge].freeze
    # Whether transport orders make sense once the queued orders are done.
    def self.deck_open?(status)
      return false unless status && status[:depth]
      status[:next_depth] ? status[:next_depth]==:surface : %i[surfacing surfaced].include?(status[:depth])
    end
    module_function
    def encode(id,status)
      bits=status[:equipment].sum { |k| 1<<EQUIPMENT.index(k) }
      row=[id,bits,FleetRules::MODES.index(status[:mode]),status[:slots],status[:refit],status[:risk]]
      row<<DEPTHS.index(status[:depth])+4*NEXT_DEPTHS.index(status[:next_depth]) if status[:depth]
      row
    end
  end

  module RemoteFleet
    private
    def apply_producer_rows(data,ids)
      Array(data['jobs']).each do |id,repeat,training,queued,cancel,research,paused,resuming,upgrade,resume_upgrade|
        next unless ids.include?(id)
        @order_factories[id]={repeat:enum(repeat),training:enum(training),queued:queued.to_i,
          cancel_research:cancel==true,research:enum(research),paused_research:enum(paused),resuming:resuming==true,
          paused_upgrade:enum(upgrade),upgrade_resuming:resume_upgrade==true}
      end
      apply_fleet_rows(data['fleet'],ids)
    end

    def apply_fleet_rows(rows,ids)
      ids.each { |id| @fleet.delete(id) }
      Array(rows).first(8).each do |id,bits,mode,slots,refit,risk,depth|
        next unless ids.include?(id) && bits.is_a?(Integer) && bits.between?(0,127) && mode.is_a?(Integer) && mode.between?(0,3)
        next unless slots.is_a?(Array) && slots.size<=2 && slots.all? { |s| s.nil? ||
          s.is_a?(Array) && s.size==2 && s[0].is_a?(Integer) && s[0].between?(1,2**31-1) &&
          s[1].is_a?(Integer) && s[1].between?(0,12) }
        next unless risk.is_a?(Integer) && risk.between?(0,100)
        next unless refit.nil? || refit.is_a?(Array) && refit.size==3 && FleetRules::TECHNOLOGIES.key?(enum(refit[0])) &&
          refit[1].is_a?(Integer) && refit[1].between?(0,600) && [true,false].include?(refit[2])
        @fleet[id]={equipment:FleetProjection::EQUIPMENT.each_with_index.filter_map { |k,i| k if (bits&(1<<i))!=0 },
          mode:FleetRules::MODES[mode],slots:Array(slots).first(2),
          refit:refit.is_a?(Array) ? [enum(refit[0]),refit[1],refit[2]] : nil,risk:risk}
        next unless depth.is_a?(Integer) && depth.between?(0,11)
        @fleet[id][:depth]=FleetProjection::DEPTHS[depth%4]
        following=FleetProjection::NEXT_DEPTHS[depth/4]
        @fleet[id][:next_depth]=following if following
      end
    end
  end
end
