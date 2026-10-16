require_relative 'engine'
require_relative 'doors'
require_relative 'turn_settings'

module GameRoomDeathmatch
  class AimAssist
    SOUNDS = {target_lock: 'deathmatch_target_lock'}.freeze
    LOCK_INTERVAL = 0.15
    RADAR_INTERVAL = 0.304
    RADAR_MIN_INTERVAL = 0.12

    def self.radar_interval(difference)
      RADAR_MIN_INTERVAL + [difference.abs, 20.0].min / 20.0 * (RADAR_INTERVAL - RADAR_MIN_INTERVAL)
    end

    def self.target(players, viewer, heading: nil, map: nil, doors: nil, teams: nil, approximate: false, retain_jumping_target: nil)
      return unless viewer.is_a?(Integer) && players[viewer]
      offset = heading ? heading - players[viewer][2] : 0.0
      options = {aim_offset: offset, map: map, doors: doors, teams: teams, retain_jumping_target: retain_jumping_target}
      target = Engine.target_in_aim(players, viewer, **options)
      return target unless target && approximate
      # Wire coordinates can each differ by half a unit in the last decimal.
      # Confirm a lock just inside that uncertainty, not on a possibly false
      # tangent. Actual shots keep their original radius and range.
      quantum = 10.0**-Engine::WIRE_PRECISION
      shooter, opponent = players.values_at(viewer, target)
      distance = Math.hypot(opponent[0] - shooter[0], opponent[1] - shooter[1])
      margin = Math.sqrt(2) * quantum + distance * Math.sin(quantum * Math::PI / 360)
      safe = Engine.target_in_aim(players, viewer, **options, hit_radius: [0.7 - margin, 0].max)
      target if safe == target
    end

    attr_accessor :approximate

    def map=(map)
      return if @map.equal?(map)
      @map, @doors = map, map && Doors.new(map)
      @closed_door_state = @doors&.state
    end

    def update(snapshot, viewer:, teams:)
      @snapshot, @viewer, @teams = snapshot, viewer, teams
      @doors.apply_state(@closed_door_state) if @doors && (!snapshot || !@doors.apply_state(snapshot['d']))
    end

    def target(heading, retain_jumping_target: nil)
      return unless @snapshot
      self.class.target(@snapshot['p'], @viewer, heading: heading, map: @map, doors: @doors, teams: @teams,
        approximate: @approximate, retain_jumping_target: retain_jumping_target)
    end
  end

  class KeyboardTurn
    TURN_STEP = TurnSettings::DEFAULTS.fetch('turn_step').to_f
    TURN_START_DELAY = TurnSettings::DEFAULTS.fetch('turn_hold_delay_ms') / 1000.0
    TURN_RAMP = TurnSettings::DEFAULTS.fetch('turn_ramp')
    TURN_START_SPEED = TurnSettings::DEFAULTS.fetch('turn_start_speed')
    TURN_MAX_SPEED = TurnSettings::DEFAULTS.fetch('turn_max_speed')
    MAX_DELTA = 720.0
    SCAN_STEP = 0.25
    BRAKE_TIME = 0.3

    attr_accessor :assist

    def initialize
      configure({})
    end

    def configure(values)
      settings = TurnSettings.normalize(values)
      @step, @start_speed, @max_speed, @ramp = settings.values_at('turn_step', 'turn_start_speed', 'turn_max_speed', 'turn_ramp')
      @start_delay = settings.fetch('turn_hold_delay_ms') / 1000.0
      @assist = values['aim_assist'] != false && values['aim_brake'] != false
      reset
    end

    def reset
      @direction, @started, @last, @target = 0, nil, nil, nil
      @braking = false
      @brake_until = nil
    end

    def press(direction, now, heading, &lock)
      lock = nil unless @assist
      @direction, @started, @last = direction, now, now
      previous = lock&.call(heading)
      @target = lock&.call((heading + direction * @step) % 360)
      # A deliberate fresh press can leave an existing lock. Acquiring a new
      # target with the initial step must brake just like continuous turning.
      @braking = !!(@target && @target != previous)
      @brake_until = now + BRAKE_TIME if @braking
      direction * @step
    end

    def update(direction, now, heading, retain: nil, &lock)
      if direction.zero?
        reset
        return 0.0
      end
      return press(direction, now, heading, &lock) if direction != @direction
      return 0.0 if now <= @last
      if @braking
        retained = @assist && lock && query_target(heading, retain, &lock) == @target
        if retained && now < @brake_until
          @last = now
          return 0.0
        end
        # Only time after expiry contributes to resumed movement. Keep the
        # captured target until the ray leaves it, so it cannot immediately
        # rearm the brake while the same direction remains held.
        @last = [@last, @brake_until].max if retained
        @started = @last - @start_delay
        @braking = false
      end
      distance = [integral(now - @started) - integral(@last - @started), MAX_DELTA].min
      @last = now
      return 0.0 unless distance > 0
      return direction * distance unless @assist
      travel(direction * distance, heading, retain: retain, &lock)
    end

    private

    def integral(time)
      elapsed = [time - @start_delay, 0.0].max
      return @max_speed * elapsed if @ramp.zero?
      ramp = [elapsed, @ramp].min
      @start_speed * ramp + (@max_speed - @start_speed) / (2 * @ramp) * ramp**2 +
        @max_speed * [elapsed - @ramp, 0.0].max
    end

    def query_target(heading, retain)
      @target && retain ? retain.call(heading, @target) : yield(heading)
    end

    def travel(delta, heading, retain: nil, &lock)
      return delta unless block_given?
      steps = (delta.abs / SCAN_STEP).ceil
      (0..steps).each do |step|
        movement = delta * step / steps
        # Remember the captured seat through a jump even after the timer ends;
        # landing must not create a second pause while the ray still covers it.
        target = query_target((heading + movement) % 360, retain, &lock)
        entered = target && target != @target
        @target = target
        next unless entered
        @braking = true
        @brake_until = @last + BRAKE_TIME
        return movement
      end
      delta
    end
  end
end
