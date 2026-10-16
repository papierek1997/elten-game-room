ENV['ELTEN_TEST_NATIVE_UI'] = '1'
require_relative '../../support/binary_rules_load'
require_relative '../../support/deathmatch_settings'
Object.send(:remove_method, :speak)

class VoicePreviewSound
  attr_reader :asset, :closed

  def initialize(asset)
    @asset, @closed = asset, false
  end

  def close
    @closed = true
  end
end

class VoicePreviewProgram < EltenGameRoom
  attr_reader :played

  def initialize
    @contents, @played = JSON.generate('deathmatch' => {}), []
  end

  def read_json(path, default:); JSON.parse(@contents); end

  def update_json(path, default:)
    @contents = JSON.generate(yield read_json(path, default: default))
  end

  def play_sound_from_asset(asset, volume:, sample:, loop:)
    raise 'Preview must not loop' if loop
    @played << VoicePreviewSound.new(asset)
    @played.last
  end
end

GameRoomTestLocalization.use_language('en')
program = VoicePreviewProgram.new
EltenAPI::KeyboardState.reset
SpeechOutput.reset
input = $native_tutorial_driver = DeathmatchSettingsDriver.new
input.key do |form|
  categories = form.fields.first
  categories.index = categories.options.index('Character voices')
  categories.trigger(:move)
end
input.key(0x09)
input.key(0x20) do |form|
  field = form.fields[form.index]
  assert(field.header == 'Character voice: Soldier', 'Space was not pressed on the soldier voice list')
end
input.key(0x20)
input.key(0x28)
input.key(0x20)
input.key(0x09)
input.key(0x20)
input.key(0x1B)
program.send(:show_deathmatch_settings)
input.finish
voices = GameRoomDeathmatch::CharacterVoices::DATA
expected = [voices['player'][:pain][0], voices['player'][:death][0], voices['ai2'][:pain][0], voices['ai4'][:death][0]]
assets = program.played.map(&:asset)
assert(assets == expected, "Space previews differ: #{assets.inspect}")
assert(program.played.all?(&:closed), 'A preview kept playing after it was replaced or the dialog closed')
assert(JSON.parse(program.instance_variable_get(:@contents))['deathmatch'].empty?, 'Previewing changed the saved preferences')
puts 'PASS Space previews the focused character voice, alternates pain and death, stops on move and close'
