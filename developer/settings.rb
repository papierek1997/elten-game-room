require_relative 'configuration'
require_relative '../lib/game_content'
require_relative '../lib/game_room_localization'

module GameRoomDeveloper
  class SettingsSection
    using GameRoomLocalization::Translations
    attr_reader :fields

    def initialize(values, apply: nil)
      @apply = apply
      config = GameRoomDeveloper.settings(values)
      @main = ListBox.new((1..1000).map(&:to_s), header: text(_('Test main level')), index: config['main_level'] - 1, quiet: true)
      @seasonal = ListBox.new((1..1000).map(&:to_s), header: text(_('Test seasonal level')), index: config['seasonal_level'] - 1, quiet: true)
      @unlock = CheckBox.new(text(_('Unlock all professions in test matches')), checked: config['unlock_professions'])
      reset = Button.new(text(_('Reset test levels and XP for the next match')))
      reset.on(:press) do
        @main.index = @seasonal.index = 0
        @unlock.checked = false
      end
      notice = EditBox.new(text(_('Test tools')), type: EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine, quiet: true,
        text: text(_('Before starting a match, the host can change the test levels for everyone at this table. Save applies them to the next match; Cancel discards the changes. Test XP does not affect real XP or rankings.')))
      @fields = [@main, @seasonal, @unlock, reset, notice]
    end

    def label; text(_('Developer')); end

    def values
      {SETTINGS_KEY => {'main_level' => @main.index.to_i + 1,
        'seasonal_level' => @seasonal.index.to_i + 1, 'unlock_professions' => @unlock.checked == true}}
    end

    def apply
      @apply.nil? || @apply.call(values.fetch(SETTINGS_KEY))
    end

    private

    def text(value); GameRoomContent.utf8(value); end
  end
end
