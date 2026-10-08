require_relative '../axel_pong/mouse'

module GameRoomDeathmatch
  class WindowsMouse
    MODIFIERS = [0x10, 0x11, 0x12, 0x5B, 0x5C, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5].freeze

    def initialize(api: nil, window: nil)
      @api, @window = api, window
      @events = []
      @mutex = Mutex.new
    end

    def active?
      return false if @failed
      @window ||= ::EltenWindow if defined?(::EltenWindow)
      return false unless @window && @window.respond_to?(:hwnd) && @window.respond_to?(:window_proc)
      @api ||= GameRoomPong::WindowsMouse::Native.new if GameRoomPong::WindowsMouse.supported?
      @api && @window.hwnd.to_i != 0 && @api.foreground == @window.hwnd.to_i && !@api.modified?
    rescue StandardError, LoadError => error
      fail_device(error)
      false
    end

    def button_down?; @api && @api.left_down?; end
    def running?; @running && !@cancelled; end

    def start
      stop
      return false unless active?
      previous = @window.instance_variable_get(:@game_room_deathmatch_mouse)
      previous.stop if previous && !previous.equal?(self)
      unless @window.instance_variable_get(:@game_room_deathmatch_mouse_bridge)
        bridge = Module.new do
          def window_proc(hwnd, message, wparam, lparam)
            @game_room_deathmatch_mouse&.message(hwnd, message.to_i, wparam.to_i)
            super
          end
        end
        @window.singleton_class.prepend(bridge)
        @window.instance_variable_set(:@game_room_deathmatch_mouse_bridge, true)
      end
      @backend ||= GameRoomPong::WindowsMouse.new(api: @api, window: -> { @window.hwnd })
      return false unless @backend.sample
      @last_down = button_down?
      @cancelled = false
      @running = true
      @window.instance_variable_set(:@game_room_deathmatch_mouse, self)
      true
    rescue StandardError => error
      fail_device(error)
      false
    end

    def message(hwnd, message, flags)
      return unless @running && hwnd.to_i == @window.hwnd.to_i
      @mutex.synchronize do
        if message == 0x8 || (message == 0x6 && (flags & 0xffff).zero?) || (message == 0x1c && flags.zero?)
          @cancelled = true
          @events.clear
        elsif [0x100, 0x104].include?(message) && MODIFIERS.include?(flags)
          @cancelled = true
          @events.clear
        elsif [0x201, 0x202].include?(message) && !@cancelled
          if @events.length >= 128
            @cancelled = true
            @events.clear
          else
            @events << [0, message == 0x201, (flags & 0x000c) != 0 || @api.modified?]
          end
        elsif [0x204, 0x20A].include?(message) && !@cancelled && @events.length < 128
          command = if message == 0x204
            'reload'
          else
            delta = (flags >> 16) & 0xffff
            delta -= 0x10000 if delta >= 0x8000
            delta > 0 ? 'weapon_previous' : 'weapon_next' unless delta.zero?
          end
          @events << [0, nil, (flags & 0x000c) != 0 || @api.modified?, command] if command
        end
      end
    rescue StandardError => error
      @cancelled = true
      fail_device(error)
    end

    def drain
      delta = @backend.sample if running? && active?
      unless delta
        stop
        return []
      end
      events = @mutex.synchronize { value, @events = @events, []; value }
      held = delta[2]
      events << [0, held, false] if events.none? { |_x, down, _mod| down != nil } && held != @last_down
      @last_down = held
      [[delta[0], nil, false]] + events
    rescue StandardError => error
      stop
      fail_device(error)
      []
    end

    def stop
      @running = false
      @mutex.synchronize { @events.clear }
      if @window && @window.instance_variable_get(:@game_room_deathmatch_mouse).equal?(self)
        @window.instance_variable_set(:@game_room_deathmatch_mouse, nil)
      end
      @backend&.suspend
      nil
    end

    private

    def fail_device(error)
      @failed = true
      Log.warning("Deathmatch mouse disabled: #{error.class}: #{error.message}") if defined?(Log)
    end
  end
end
