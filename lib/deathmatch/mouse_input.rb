require_relative 'windows_mouse'

module GameRoomDeathmatch
  class MouseInput
    SENSITIVITY = 0.25

    def initialize(device: WindowsMouse.new)
      @device = device
    end

    def sample(active:, enabled: true)
      unless @device && active && @device.active?
        clear
        return {aim: 0, fire: false}
      end
      unless @device.running?
        @blocked = @device.button_down?
        @held = false
        @device.start
        return {aim: 0, fire: false}
      end
      aim, pressed, commands = 0, false, []
      events = @device.drain
      unless @device.running?
        clear
        return {aim: 0, fire: false}
      end
      unless enabled
        @blocked, @held = @device.button_down?, false
        return {aim: 0, fire: false}
      end
      events.each do |x, button, modified, command|
        commands << command if command && !modified && commands.length < 4
        aim += x unless modified
        if button == false
          @blocked = @held = false
        elsif button == true
          @blocked = true if modified
          @held = !@blocked
          pressed = true if @held
        end
      end
      @held = false unless @device.button_down?
      {aim: (aim * SENSITIVITY).remainder(360), fire: pressed || @held, commands: commands}
    end

    def discard
      @device.drain if @device&.running?
      @blocked, @held = @device&.button_down?, false
    end

    def clear
      @device&.stop
      @held = false
    end
  end
end
