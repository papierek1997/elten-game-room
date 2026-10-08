require_relative 'engine'
require_relative 'doors'

module GameRoomDeathmatch
  class AimAssist
    SOUNDS = {target_lock: 'deathmatch_target_lock'}.freeze
    LOCK_INTERVAL = 0.15
    RADAR_INTERVAL = 0.304
    RADAR_MIN_INTERVAL = 0.12

    def self.radar_interval(difference)
      RADAR_MIN_INTERVAL + [difference.abs, 20.0].min / 20.0 * (RADAR_INTERVAL - RADAR_MIN_INTERVAL)
    end

    def self.target(players, viewer, heading: nil, map: nil, doors: nil, teams: nil)
      return unless viewer.is_a?(Integer) && players[viewer]
      offset = heading ? heading - players[viewer][2] : 0.0
      Engine.target_in_aim(players, viewer, aim_offset: offset, map: map, doors: doors, teams: teams)
    end

    def map=(map)
      return if @map.equal?(map)
      @map, @doors = map, map && Doors.new(map)
      @closed_door_state = @doors&.state
    end

    def update(snapshot, viewer:, teams:)
      @snapshot, @viewer, @teams = snapshot, viewer, teams
      @doors.apply_state(@closed_door_state) if @doors && (!snapshot || !@doors.apply_state(snapshot['d']))
    end

    def target(heading)
      return unless @snapshot
      self.class.target(@snapshot['p'], @viewer, heading: heading, map: @map, doors: @doors, teams: @teams)
    end
  end

  class KeyboardTurn
    TURN_STEP = 1.0
    TURN_START_DELAY = 0.12
    TURN_RAMP = 0.5
    TURN_START_SPEED = 90.0
    TURN_MAX_SPEED = 459.0
    MAX_DELTA = 720.0
    SCAN_STEP = 0.25
    BRAKE_TIME = 0.195
    PLAIN_SPEED = 150.0 * 1.23

    attr_accessor :assist

    def initialize
      @assist = true
      reset
    end

    def reset
      @direction, @started, @last, @target = 0, nil, nil, nil
    end

    def press(direction, now, heading, &lock)
      lock = nil unless @assist
      @direction, @started, @last = direction, now, now
      @target = lock&.call((heading + direction * TURN_STEP) % 360)
      direction * TURN_STEP
    end

    def update(direction, now, heading, &lock)
      if direction.zero?
        reset
        return 0.0
      end
      return press(direction, now, heading, &lock) if direction != @direction
      return 0.0 if now <= @last
      distance = [integral(now - @started) - integral(@last - @started), MAX_DELTA].min
      @last = now
      return 0.0 unless distance > 0
      return direction * distance unless @assist
      travel(direction * distance, now, heading, &lock)
    end

    private

    def integral(time)
      elapsed = [time - TURN_START_DELAY, 0.0].max
      return PLAIN_SPEED * elapsed unless @assist
      ramp = [elapsed, TURN_RAMP].min
      TURN_START_SPEED * ramp + (TURN_MAX_SPEED - TURN_START_SPEED) / (2 * TURN_RAMP) * ramp**2 +
        TURN_MAX_SPEED * [elapsed - TURN_RAMP, 0.0].max
    end

    def travel(delta, now, heading)
      return delta unless block_given?
      steps = (delta.abs / SCAN_STEP).ceil
      (0..steps).each do |step|
        movement = delta * step / steps
        target = yield((heading + movement) % 360)
        entered = target && target != @target
        @target = target
        next unless entered
        @last = now + BRAKE_TIME
        @started = @last - TURN_START_DELAY
        return movement
      end
      delta
    end
  end
end
