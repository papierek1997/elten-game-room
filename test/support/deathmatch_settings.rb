require_relative 'background_help_native'
require File.join(EltenTestHost.root, 'src/ui/controls/check_box')
Object.const_set(:CheckBox, EltenAPI::Controls::CheckBox) unless defined?(CheckBox)
require File.join(EltenTestHost.root, 'src/ui/controls/grid_box')
Object.const_set(:GridBox, EltenAPI::Controls::GridBox) unless defined?(GridBox)
def SpeechOutput.list; []; end

class DeathmatchSettingsDriver
  attr_reader :forms, :now, :checks
  attr_accessor :advance

  def initialize
    @steps, @forms, @now, @checks = [], [], 0.0, 0
  end

  def key(code = nil, &verify)
    @steps << [code, verify]
    self
  end

  def tick(form)
    @now += 0.02
    @advance&.call
    code = nil
    if @release_frame
      @release_frame = false
    elsif form.instance_variable_get(:@wait)
      @forms << form unless @forms.include?(form)
      step = @steps.shift
      raise "Unexpected wait in #{form.fields.map(&:class)}" unless step
      code, verify = step
      warn("settings #{@checks}: #{form.fields.first.class} index=#{form.index} key=#{code.inspect}") if ENV['DEATHMATCH_SETTINGS_TRACE']
      verify&.call(form)
      @checks += 1
      @release_frame = code != nil
    end
    keys = Array(code)
    state = "\0" * 256
    keys.each { |key| state.setbyte(key, 0x80) }
    events = keys.map { |key| [key, true, state] } + keys.reverse.map { |key| [key, false] }
    EltenAPI::KeyboardState.update(raw_state: "\0" * 256, events: events, now: @now,
      pressed_implies_held: false, synthesize_repeats: false)
    $input_frame_serial = $input_frame_serial.to_i + 1
    $keyboard_state_frame_serial = $input_frame_serial
    $keyboard_state_frame_thread = Thread.current
    $activecontrols = []
  end

  def finish
    assert(@steps.empty?, "Unconsumed settings inputs: #{@steps.length}")
    assert(@forms.all? { |form| form.instance_variable_get(:@timers).empty? }, 'Settings left a modal timer running')
  end
end
