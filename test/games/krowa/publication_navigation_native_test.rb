require_relative '../../support/game_option_editor_native'
NativeOptionSource.load(File.join(NativeOptionSource::ROOT, 'games/krowa_support/client.rb'))

def assert(condition, message)
  NativeOptionTest.assert(condition, message)
end

# Reuse the shared native keyboard/frame driver, not a second keyboard model.
class KrowaPublicationDriver < NativeOptionTest::Driver
  def initialize(gallery: false, tower: false)
    @game = EltenGameRoom::GAME_REGISTRY.build('krowa')
    @program = NativeOptionTest::Program.new
    @raw_keys, @frames = [], 0
    client = GameRoomGames::KrowaClient.allocate
    client.instance_variable_set(:@program, @program)
    client.instance_variable_set(:@game, @game)
    client.instance_variable_set(:@profile, Struct.new(:data).new({'gallery' => {
      'kot' => {'attempts' => 7, 'at' => 1, 'words' => ['kot']},
      'żółć' => {'attempts' => 2, 'at' => 2}
    }}))
    NativeOptionUI.driver = self
    @fiber = Fiber.new do
      if gallery
        client.send(:gallery_dialog)
      else
        client.send(:publication_choice, 'Publish result?', decline: tower ? :declined : nil)
      end
    end
    @form = @fiber.resume
    raise 'Krowa did not enter the native form' unless @fiber.alive? && @form.instance_of?(GameRoomUI::Form)
    @fields = @form.fields.dup
    pristine
  end

end

NativeOptionTest.native_method(ListBox, :update, 'src/ui/controls/list_box.rb')
NativeOptionTest.native_method(Form, :wait, 'src/ui/form.rb')
choices = [:with_attempts, :without_attempts, nil]
labels = {
  'en' => ['Publish', 'Publish without attempt list', 'Do not publish'],
  'pl' => ['Opublikuj', 'Opublikuj bez listy prób', 'Nie publikuj']
}
mode_labels = {
  'en' => ['Word Tower - solo play', 'Word Tower - team play'],
  'pl' => ['Wieża Słów - gra solo', 'Wieża Słów - gra zespołowa'],
  'cs' => ['Věž slov - hra pro jednoho', 'Věž slov - společná hra'],
  'es' => ['Torre de palabras - en solitario', 'Torre de palabras - en equipo'],
  'ru' => ['Башня слов - одиночная игра', 'Башня слов - совместная игра']
}

%w[en pl cs es ru].each do |language|
  NativeOptionTest.language = language
  game = EltenGameRoom::GAME_REGISTRY.build('krowa')
  order = %w[daily tower_solo tower random race]
  definition = game.option_definitions.find { |option| option.key == 'variant' }
  assert(definition.choices.map(&:value) == order, "#{language}: Krowa variants are out of order")
  %w[tower_solo tower].each do |mode|
    editor = NativeOptionTest::Driver.new(game, creating_table: true)
    variant = editor.focus('variant')
    assert(variant.options.length == order.length && variant.options[1, 2] == mode_labels.fetch(language),
      "#{language}: the form did not show both translated Tower variants")
    order.index(mode).times { editor.press([40]) }
    editor.press([9])
    assert(!editor.visible?('length') && editor.form.fields[editor.form.index].equal?(editor.form.accept_button),
      "#{language}: Tab exposed another Tower option")
    editor.press([13])
    assert(editor.finished.fetch(:game_options).values_at('variant', 'tower_mode') == [mode, nil],
      "#{language}: the editor did not save the selected Tower variant")
  end

  [0, 1, 2, :escape].each do |choice|
    driver = KrowaPublicationDriver.new
    list = driver.form.fields.first
    assert(driver.form.index == 0 && list.index == 0, "#{language}: initial focus must be Publish")
    assert(list.options == labels[language], "#{language}: publication labels changed") if labels.key?(language)
    if choice == :escape
      driver.press([39]); driver.press([27])
      assert(driver.finished.nil?, "#{language}: Escape did not cancel publication")
    else
      choice.times { driver.press([39]) }
      assert(list.index == choice, "#{language}: Right did not reach choice #{choice}")
      if choice > 0
        driver.press([37])
        assert(list.index == choice - 1, "#{language}: Left did not move back")
        driver.press([39])
      end
      driver.press([13])
      assert(driver.finished == choices[choice], "#{language}: Enter chose the wrong publication mode")
    end
    driver.pristine
  end

  tower = KrowaPublicationDriver.new(tower: true)
  2.times { tower.press([39]) }
  tower.press([13])
  assert(tower.finished == :declined, "#{language}: explicit Tower refusal was treated as Escape")
  tower.pristine

  driver = KrowaPublicationDriver.new(gallery: true)
  gallery, attempts = driver.form.fields.first(2)
  assert(gallery.options.first.start_with?('żółć:'), "#{language}: newest gallery entry moved")
  assert(gallery.options.last.start_with?('kot: 7'), "#{language}: gallery lost the attempt count")
  assert(gallery.options.map { |text| text.scan(/\d+/) } == [['2'], ['7']], "#{language}: gallery still includes word lengths")
  driver.press([40])
  assert(gallery.index == 1, "#{language}: gallery Down navigation changed")
  driver.press([9])
  assert(driver.form.fields[driver.form.index].equal?(attempts) && attempts.options == ['kot. 3'],
    "#{language}: gallery attempt list is no longer under Tab")
  driver.press([27])
  driver.finished
  driver.pristine
end

puts 'PASS Krowa native controls: separate Tower variants, publication, and gallery histories in five languages'
