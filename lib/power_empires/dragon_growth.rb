# frozen_string_literal: true

module GameRoomPowerEmpires
  # The same dragon keeps its orders, number, cooldown and birth tick.
  # Only permanent dragons are scheduled. No roster scan on ordinary ticks.
  module DragonGrowth
    Stage=Struct.new(:age,:health,:armor,:damage,:reach,:places,:flight_speed,:attack_ticks)
    STAGES=[
      Stage.new(0,30,0,4,4,3,1.75,16),
      Stage.new(6*240,40,0.5,4,5,3,2.0,14),
      Stage.new(15*240,55,1,6,6,4,2.25,12),
      Stage.new(60*240,70,1.5,7,7,4,2.5,8)
    ].each(&:freeze).freeze

    def self.valid_stage?(index)
      index.is_a?(Integer) && index.between?(0,STAGES.size-1)
    end

    private

    def register_dragon(u)
      u.dragon_stage=0
      u.hatched_at=@tick
      (@growing_dragons||={})[u.id]=u
      due=@tick+STAGES[1].age
      @growth_due=due if !@growth_due || due<@growth_due
    end

    def advance_dragons
      return unless @growth_due && @tick>=@growth_due
      @growth_due=nil
      # Insertion order gives priority to the oldest, then creation order.
      @growing_dragons.delete_if do |_,u|
        current=STAGES.fetch(u.dragon_stage)
        following=STAGES[u.dragon_stage+1]
        due=u.hatched_at+following.age
        if @tick>=due
          extra=following.places-current.places
          if extra.zero? || @economies[u.seat].reserve_growth(extra)
            u.hp+=following.health-current.health
            u.dragon_stage+=1
            notice(u.seat,:dragon_grown,u.sector,u.dragon_stage)
            update_dragon_sight(u)
            u.growth_waiting=false
            @sector_dirty[u.sector]=true
            next true unless (following=STAGES[u.dragon_stage+1])
            due=u.hatched_at+following.age
          else
            notice(u.seat,:growth_waiting,u.sector,nil) unless u.growth_waiting
            u.growth_waiting=true
            due=@tick+4
          end
        end
        @growth_due=due if !@growth_due || due<@growth_due
        false
      end
    end

    def prepare_dragon_attacks
      return unless (template=@weapons[:dragon])
      @dragon_attacks=STAGES.map do |stage|
        air=template.dup
        air.power=stage.damage.to_f
        air.max=metres(stage.reach)
        air.period=stage.attack_ticks
        land=template.dup
        land.power=stage.damage/2.0
        land.max=metres(4)
        [air.freeze,land.freeze].freeze
      end.freeze
    end
  end
end
