require_relative 'echo_compensation'
require_relative 'echo_front'

module GameRoomDeathmatch
  class EchoEffect < ::SoundEffect
    MAX_TAPS = 6
    MAX_DELAY = 0.021
    MIN_GAIN = 0.01
    OUTPUT_GAIN = 1.0656654331987974
    FRAME_MS = 20
    DOWN = [0.0, -1.0, 0.0].freeze
    BRIGHT_FULL_CELLS = 7.0
    BRIGHT_NONE_CELLS = 9.0
    LATE_CAP_START = 0.002
    LATE_CAP_START_DB = 12.0
    LATE_CAP_SLOPE_DB = 2400.0
    LATE_CAP_FLOOR_DB = -12.0

    def self.late_cap(delay)
      decibels = LATE_CAP_START_DB - LATE_CAP_SLOPE_DB * [delay - LATE_CAP_START, 0.0].max
      10**([decibels, LATE_CAP_FLOOR_DB].max / 20.0)
    end

    def self.available?
      !!(defined?(::Audio3DEffect) && ::Audio3DEffect.engine(48_000, FRAME_MS))
    end

    def initialize
      @mutex = Mutex.new
      @handles = []
      @pending = {foot: DOWN, taps: [].freeze, gain: 1.0, source_samples: nil}.freeze
      reset
    end

    def configure(foot:, taps:, gain:, source_samples: nil, brightness: 0.0, front_profile: nil)
      strength = finite_number(gain, 0.0..Float::INFINITY)
      brightness = finite_number(brightness, 0.0..EchoCompensation::MAX_AMOUNT)
      length = source_samples.nil? ? nil : Integer(source_samples)
      raise ArgumentError, 'source_samples must be a nonnegative integer' if length && (length < 0 || length != source_samples)
      selected = taps.map do |tap|
        material = tap.fetch(:material)
        raise ArgumentError, 'Unknown echo material' unless [:wall, :door].include?(material)
        {delay: finite_number(tap.fetch(:delay), 0.0..MAX_DELAY),
         gain: finite_number(tap.fetch(:gain), 0.0..Float::INFINITY),
         position: coordinates(tap.fetch(:position)), material: material,
         normal: tap[:normal] && coordinates(tap[:normal]),
         bright: bright_weight(tap[:distance]),
         distance: tap[:distance].nil? ? nil : finite_number(tap[:distance], 0.0..Float::INFINITY),
         frontal: tap[:frontal] == true}.freeze
      end
      selected = selected.select { |tap| tap[:gain] * strength >= MIN_GAIN }
      selected = selected.sort_by { |tap| -tap[:gain] }.first(MAX_TAPS).freeze
      pending = {foot: coordinates(foot), taps: selected, gain: strength, source_samples: length,
        brightness: brightness, front_profile: front_profile}.freeze
      @mutex.synchronize { @pending = pending }
      self
    end

    def output_channels(_channels, _frequency) = 2
    def latency_ms = FRAME_MS / 2.0

    def reset
      @mutex.synchronize do
        release_effects
        @current = @pending
        @seen = 0
        @closed = @finished = false
      end
      self
    end

    def close
      @mutex.synchronize do
        release_effects
        @closed = true
      end
    end

    def audio_clone
      configuration = @mutex.synchronize { @pending }
      self.class.new.configure(**configuration).tap(&:reset)
    end

    def process(audio, frequency, channels)
      @mutex.synchronize do
        raise 'Echo effect is closed' if @closed
        raise ArgumentError, 'Echo requires mono or stereo float frames' unless [1, 2].include?(channels) && audio.bytesize % (channels * 4) == 0
        return ''.b if audio.empty? || @finished
        prepare(frequency) unless @engine
        raise ArgumentError, 'Sample rate changed without reset' unless frequency == @frequency
        count = audio.bytesize / channels / 4
        length = @current[:source_samples]
        raise ArgumentError, 'Oversized echo frame' if count > @samples || (length && @seen + count > length)
        @seen += count
        final = length && @seen == length
        output_samples = count + (final ? @tail_samples : 0)
        data = render_frame(audio, channels, count)
        result = data.byteslice(0, [output_samples, @samples].min * 8)
        remaining = output_samples - @samples
        while remaining > 0
          result << render_frame(@silence, 1, @samples).byteslice(0, [remaining, @samples].min * 8)
          remaining -= @samples
        end
        @finished = true if final
        result
      end
    end

    private

    def finite_number(value, range)
      number = Float(value)
      raise ArgumentError, 'Invalid echo parameter' unless number.finite? && range.cover?(number)
      number
    end

    def bright_weight(distance)
      return 1.0 if distance.nil?
      cells = finite_number(distance, 0.0..Float::INFINITY)
      ((BRIGHT_NONE_CELLS - cells) / (BRIGHT_NONE_CELLS - BRIGHT_FULL_CELLS)).clamp(0.0, 1.0)
    end

    def coordinates(value)
      raise ArgumentError, 'Echo direction needs three coordinates' unless value.is_a?(Array) && value.size == 3
      result = value.map { |number| finite_number(number, -1.0..1.0) }
      raise ArgumentError, 'Echo direction cannot be zero' if result.all?(&:zero?)
      result.freeze
    end

    def release_effects
      @handles.each { |handle| @engine.remove_effect(handle) }
      @handles.clear
      @engine = nil
    end

    def prepare(frequency)
      raise ArgumentError, 'Invalid echo sample rate' unless frequency.is_a?(Numeric) && frequency.finite? && frequency >= 50
      @frequency = frequency
      @samples = (frequency * FRAME_MS / 1000.0).to_i
      @engine = ::Audio3DEffect.engine(frequency, FRAME_MS)
      raise 'Steam Audio unavailable' unless @engine
      taps = EchoFront.apply(@current[:taps], @current[:front_profile], @current[:gain])
      taps = taps.map { |tap| tap.merge(samples: (tap[:delay] * frequency).round) }
      @groups = taps.group_by { |tap| direction_cell(tap[:position]) }.values
      (@groups.size + 1).times do
        handle = @engine.add_effect(1)
        raise 'Cannot allocate echo binaural effect' unless handle.is_a?(Integer) && handle >= 0
        @handles << handle
        @engine.set_bilinear(handle, false)
      end
      prepare_buffers(taps)
    rescue StandardError
      release_effects
      raise
    end

    def prepare_buffers(taps)
      @tail_samples = taps.map { |tap| tap[:samples] }.max || 0
      @history_bytes = [@tail_samples * 4, 4].max
      @history = "\0".b * @history_bytes
      @door_history = @history.dup
      @silence = "\0".b * (@samples * 4)
      @packed, @group_packed, @input, @door_input, @door_packed = Array.new(5) { ''.b }
      @mono, @mix, @filtered = Array.new(3) { Array.new(@samples, 0.0) }
      @door = taps.any? { |tap| tap[:material] == :door }
      @alpha = 1.0 - Math.exp(-2.0 * Math::PI * 250.0 / @frequency)
      @lowpass = 0.0
      @brightness = @current.fetch(:brightness, 0.0)
      @brighten = @brightness > 0 && taps.any? { |tap| tap[:material] == :wall && tap.fetch(:bright, 1.0) > 0 }
      @bright_alpha = 1.0 - Math.exp(-2.0 * Math::PI * EchoCompensation::CUTOFF_HZ / @frequency)
      @bright_low1 = @bright_low2 = 0.0
      @brightened = @brighten ? Array.new(@samples, 0.0) : nil
      @bright_history = @history.dup
      @bright_input, @bright_packed = ''.b, ''.b
    end

    def direction_cell(position)
      x, y, z = position
      azimuth = Math.atan2(x, -z) * 180.0 / Math::PI
      elevation = Math.atan2(y, Math.sqrt(x * x + z * z)) * 180.0 / Math::PI
      [(azimuth / 5.0).round % 72, (elevation / 10.0).round]
    end

    def pack_input(audio, channels, count)
      if channels == 2
        stereo = audio.unpack('e*')
        i = 0
        while i < count
          @mono[i] = (stereo[i * 2] + stereo[i * 2 + 1]) * 0.5
          i += 1
        end
        @mono.fill(0.0, count, @samples - count)
        @packed.clear
        @mono.pack('e*', buffer: @packed)
      else
        @packed.replace(audio)
        @packed << @silence.byteslice(0, (@samples - count) * 4) if count < @samples
      end
    end

    def render_frame(audio, channels, count)
      pack_input(audio, channels, count)
      @input.replace(@history) << @packed
      filter_frame if @door
      brighten_frame if @brighten
      output = @engine.process(@handles[0], @packed, *@current[:foot]).unpack('e*')
      @groups.each_with_index do |group, index|
        data, multiplier = group_input(group)
        values = @engine.process(@handles[index + 1], data, *group[0][:position]).unpack('e*')
        i = 0
        while i < output.size
          output[i] += values[i] * multiplier
          i += 1
        end
      end
      @history.replace(@input.byteslice(-@history_bytes, @history_bytes))
      @door_history.replace(@door_input.byteslice(-@history_bytes, @history_bytes)) if @door
      @bright_history.replace(@bright_input.byteslice(-@history_bytes, @history_bytes)) if @brighten
      i = 0
      while i < output.size
        output[i] *= OUTPUT_GAIN
        i += 1
      end
      output.pack('e*')
    end

    def tap_gain(tap)
      [tap[:gain] * @current[:gain], self.class.late_cap(tap[:delay])].min
    end

    def group_input(group)
      if group.size == 1
        tap = group[0]
        [delayed_frame(tap), tap_gain(tap)]
      else
        @mix.fill(0.0)
        group.each do |tap|
          values = delayed_frame(tap).unpack('e*')
          gain = tap_gain(tap)
          i = 0
          while i < @samples
            @mix[i] += values[i] * gain
            i += 1
          end
        end
        @group_packed.clear
        [@mix.pack('e*', buffer: @group_packed), 1.0]
      end
    end

    def delayed_frame(tap)
      return delayed_slice(@door_input, tap) if tap[:material] == :door
      weight = @brighten ? tap.fetch(:bright, 1.0) : 0.0
      return delayed_slice(@input, tap) if weight <= 0.0
      return delayed_slice(@bright_input, tap) if weight >= 1.0
      plain = delayed_slice(@input, tap).unpack('e*')
      bright = delayed_slice(@bright_input, tap).unpack('e*')
      i = 0
      while i < plain.size
        plain[i] += weight * (bright[i] - plain[i])
        i += 1
      end
      plain.pack('e*')
    end

    def delayed_slice(source, tap)
      source.byteslice(@history_bytes - tap[:samples] * 4, @samples * 4)
    end

    def brighten_frame
      samples = @packed.unpack('e*')
      low1, low2 = @bright_low1, @bright_low2
      i = 0
      while i < @samples
        value = samples[i]
        low1 += @bright_alpha * (value - low1)
        high = value - low1
        low2 += @bright_alpha * (high - low2)
        @brightened[i] = value + @brightness * (high - low2)
        i += 1
      end
      @bright_low1, @bright_low2 = low1, low2
      @bright_packed.clear
      @brightened.pack('e*', buffer: @bright_packed)
      @bright_input.replace(@bright_history) << @bright_packed
    end

    def filter_frame
      samples = @packed.unpack('e*')
      state = @lowpass
      i = 0
      while i < @samples
        value = samples[i]
        state += @alpha * (value - state)
        @filtered[i] = 0.9 * value - 0.3 * state
        i += 1
      end
      @lowpass = state
      @door_packed.clear
      @filtered.pack('e*', buffer: @door_packed)
      @door_input.replace(@door_history) << @door_packed
    end
  end
end
