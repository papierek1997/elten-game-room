# frozen_string_literal: true
module GameRoomPowerEmpires
  # An optional table rule for battles in which nothing happens any more.
  # The period is real time at the table's speed, but it is counted in
  # simulation steps, so that a successor reaches the same decision.
  # Fighting, losses, deliveries, recruits, buildings and research start it
  # again: a battle can never end while somebody is still fighting.
  module TimePressure
    CHOICES=[0,5,10,15,20,30,45,60].freeze

    def enable_time_pressure(minutes,speed)
      raise ArgumentError,'battle already running' unless @tick.zero?
      raise ArgumentError,'invalid time pressure' unless CHOICES.include?(minutes)
      return if minutes.zero?
      @pressure_minute=(240*speed).to_i
      @pressure_limit=minutes*@pressure_minute
      @pressure_since=0
    end

    private

    def note_battle; @pressure_since=@tick if @pressure_limit; end

    def check_time_pressure
      return if !@pressure_limit || @outcome
      progress=[@scores.flatten,@known.map(&:size)]
      if progress!=@pressure_progress
        @pressure_progress=progress
        note_battle
      end
      quiet=@tick-@pressure_since
      if quiet==@pressure_limit-@pressure_minute
        @public_seats.times { |seat| notice(seat,:stalemate_warning,0,nil) }
      elsif quiet>=@pressure_limit
        @outcome=:draw
        @public_seats.times { |seat| notice(seat,:stalemate,0,@pressure_limit/@pressure_minute) }
      end
    end
  end
end
