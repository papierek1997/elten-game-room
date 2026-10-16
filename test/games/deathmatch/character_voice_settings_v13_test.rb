ENV['ELTEN_TEST_NATIVE_UI'] = '1'
require_relative '../../support/binary_rules_load'
require_relative '../../support/deathmatch_settings'
Object.send(:remove_method, :speak)

class CharacterVoiceSettingsProgram < EltenGameRoom
  attr_reader :writes, :contents
  attr_accessor :fail_save

  def initialize
    @contents, @writes = JSON.generate('deathmatch' => {'echo' => false, 'echo_strength' => 9}), 0
  end

  def read_json(path, default:); JSON.parse(@contents); end

  def update_json(path, default:)
    raise IOError, 'disk unavailable' if @fail_save
    @contents = JSON.generate(yield read_json(path, default: default))
    @writes += 1
  end
end

def voice_driver
  EltenAPI::KeyboardState.reset
  SpeechOutput.reset
  $native_tutorial_driver = DeathmatchSettingsDriver.new
end

%w[en pl ru].each do |language|
  GameRoomTestLocalization.use_language(language)
  program = CharacterVoiceSettingsProgram.new
  labels = language == 'pl' ? ['Głos postaci: Żołnierz', 'Głos postaci: Berserker', 'Głos postaci: Partyzant', 'Głos postaci: Najemnik'] :
    ['Character voice: Soldier', 'Character voice: Berserker', 'Character voice: Partisan', 'Character voice: Mercenary']
  word = language == 'pl' ? 'Głos' : 'Voice'
  input = voice_driver
  input.key(0x23).key(0x26).key(0x09) do |form|
    assert(form.fields.first.options[3] == (language == 'pl' ? 'Głosy postaci' : 'Character voices'), 'Category translation differs')
    hidden = form.instance_variable_get(:@hidden)
    assert(hidden[1..6].all? && hidden[7..10].none? && hidden[11], 'Voice category exposes unrelated settings')
  end
  labels.each_with_index do |label, index|
    input.key(0x23) do |form|
      field = form.fields[7 + index]
      assert(form.index == 7 + index && field.instance_of?(ListBox) && field.header == label, 'Voice focus is not native or labeled by profession')
      assert(field.options.length == (index.zero? ? 4 : 2), 'Profession choices differ')
      assert(field.header.encoding == Encoding::UTF_8 && field.options.all? { |text| text.encoding == Encoding::UTF_8 }, 'Binary labels were not normalized')
      assert(SpeechOutput.queue.any? { |text| text.include?(label) } && SpeechOutput.queue.any? { |text| text.include?("#{word} 1") }, 'Native focus omitted the voice name')
    end
    input.key(0x09)
  end
  input.key(0x0D) { |form| assert(form.index == 19, 'Voice Tab did not reach Save') }
  program.send(:show_deathmatch_settings)
  input.finish
  expected = GameRoomDeathmatch::CharacterVoices::BY_PROFESSION.transform_values(&:last)
  assert(program.writes == 1 && program.send(:deathmatch_preferences)['character_voices'] == expected, 'Per-profession selections were not saved')
  assert(program.send(:deathmatch_preferences)['echo'] == false && program.send(:deathmatch_preferences)['echo_strength'] == 9, 'Voice save changed echo preferences')
  stored = program.contents.dup
  [:cancel, :escape, :failure].each do |exit_kind|
    input = voice_driver
    input.key(0x23).key(0x26).key(0x09).key(0x24) do |form|
      assert(form.fields[7].index == 3, 'Reopening lost stored selection')
    end
    if exit_kind == :escape
      input.key(0x1B)
    else
      4.times { input.key(0x09) }
      input.key(0x09) if exit_kind == :cancel
      input.key(0x0D)
    end
    program.fail_save = exit_kind == :failure
    begin
      program.send(:show_deathmatch_settings)
      assert(exit_kind != :failure, 'Failed write was swallowed')
    rescue IOError
      assert(exit_kind == :failure, 'Unexpected write failure')
    end
    input.finish
    assert(program.contents == stored && program.writes == 1, 'Cancel/Escape/failed save changed persisted voices')
    assert(program.send(:deathmatch_preferences)['character_voices'] == expected, 'Dismissed edit changed active voices')
  end
  puts "PASS binary native #{language} voice settings: labels, spoken focus, keyboard selection, JSON Save/reopen, Cancel/Escape/write failure"
end
