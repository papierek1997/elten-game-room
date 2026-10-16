require_relative 'professions'
require_relative 'combat_state'
require_relative 'progression'

module GameRoomDeathmatch
  using GameRoomLocalization::Translations

  class ProfessionList < ListBox
    attr_accessor :on_choice

    def initialize
      @descriptions = [
        GameRoomContent.utf8(_('Soldier. Balanced fighter with assault rifles.')),
        GameRoomContent.utf8(_('Berserker. Stronger at low health, heals on kills and charges with melee weapons.')),
        GameRoomContent.utf8(_('Partisan. Fast, quiet fighter with a poisonous bow and sideways dodges.')),
        GameRoomContent.utf8(_('Mercenary. More health and ammunition, slower movement and protection when stationary.'))
      ]
      super(@descriptions.dup, header: GameRoomContent.utf8(_('Choose a profession')), index: 0, quiet: true)
      self.progression_level = 1
      on(:select) { @on_choice&.call(Professions::IDS[index]) }
    end

    def progression_level=(level)
      return if @progression_level == level
      @progression_level = level
      self.options = @descriptions.each_with_index.map do |description, index|
        required = Progression::PROFESSION_LEVELS.fetch(Professions::IDS.fetch(index))
        required <= level.to_i ? description : description + ' ' +
          (GameRoomContent.utf8(_('Available from level %{level}.')) % {level: required})
      end
    end

    def key_processed(key)
      key.to_s.sub(/\Akey_/, '') == 'escape' || super
    end

    def update
      if key_pressed?(:key_escape)
        @on_choice&.call('soldier')
        EltenAPI::KeyboardState.clear_current_frame
      end
      super
    end
  end

  module ProfessionSurface
    def present_progression(profile, notice)
      @choice.progression_level = profile&.fetch(:profession_level, nil) || profile&.dig(:main, :level) || 1 if @choice
      speak(notice, stop: false) if notice && !notice.empty?
    end

    def profession_locked(profession)
      level = Progression::PROFESSION_LEVELS.fetch(profession)
      speak(GameRoomContent.utf8(_('This profession is available from level %{level}.')) % {level: level})
    end

    private

    def choosing?
      @spec.respond_to?(:choosing?) && @spec.choosing?
    end

    def profession_view_identity(spec)
      return unless spec.respond_to?(:professions)
      spec.viewer ? [spec.professions[spec.viewer], spec.profession_entries[spec.viewer]] : []
    end

    def prepare_profession_choice
      return unless choosing?
      @choice = ProfessionList.new
      @choice.on_choice = ->(profession) do
        @choice_sent = @on_deathmatch_command&.call('profession', profession) unless @choice_sent
      end
    end

    def profession
      @spec.respond_to?(:professions) && @spec.viewer ? @spec.professions[@spec.viewer] : 'soldier'
    end

    def combat_rows
      @snapshot&.key?('c') ? CombatState.decode(@snapshot['c'], @snapshot['p'].length) : nil
    end

    def profession_player_name(seat)
      name = GameRoomContent.utf8(@spec.players[seat])
      return name unless @spec.respond_to?(:professions)
      id = @spec.professions[seat]
      label = {'soldier' => _('Soldier'), 'berserker' => _('Berserker'), 'partisan' => _('Partisan'),
        'mercenary' => _('Mercenary')}[id] || _('Choosing a profession')
      _('%{player}, %{profession}') % {player: name, profession: label}
    end

    def profession_health(player)
      text = _('%{health} health out of %{maximum}.') % {health: player[3], maximum: Professions.fetch(profession)[:health]}
      text += ' ' + _('Poisoned.') if combat_rows&.dig(@spec.viewer, 5).to_i > 0
      text += ' ' + (_('Lives left: %{lives}.') % {lives: @spec.lives[@spec.viewer]}) if @spec.lives
      text
    end

    def announce_poison
      row = @snapshot && @spec.viewer && @snapshot['p'][@spec.viewer]
      data = combat_rows
      return if row && row[3] > 0 && data.nil?
      source = data&.dig(@spec.viewer, 5).to_i if row
      if row && row[3] > 0 && @status.to_s.empty?
        speak(_('You are poisoned.')) if source.to_i > 0 && @poison_source.to_i != source
        speak(_('The poison has ended.')) if source.to_i.zero? && @poison_source.to_i > 0
      end
      @poison_source = source
    end

    def profession_commands(commands)
      commands.reject do |command|
        next false unless %w[ability_left ability_right].include?(command)
        data = combat_rows&.[](@spec.viewer)
        player = @snapshot && @snapshot['p'][@spec.viewer]
        error = if !Professions.fetch(profession)[:dash_cooldown] || command == 'ability_right' && profession != 'partisan'
          ''
        elsif profession == 'berserker' && player && ![4, 9].include?(player[12])
          _('Select Fists or Knife before charging.')
        elsif data && data[1] > 0
          _('Ability is not ready yet.')
        elsif player && player[10] > 0
          _('Land before using this ability.')
        end
        speak(error) if error && !error.empty?
        !error.nil?
      end
    end

    def profession_tips(values)
      preferences = Preferences
      keys = preferences.normalize(values).fetch('keys')
      keys.flat_map do |action, codes|
        label = if action.start_with?('weapon_select_')
          id = Professions.fetch(profession)[:slots][Weapons::KEY_SELECT_COMMANDS.fetch(action)]
          next [] unless id
          _('Select %{weapon}') % {weapon: weapon_name(id)}
        elsif action == 'ability_left'
          next [] unless %w[berserker partisan].include?(profession)
          profession == 'berserker' ? _('Charge forward') : _('Dodge left')
        elsif action == 'ability_right'
          next [] unless profession == 'partisan'
          _('Dodge right')
        else
          preferences.label(action)
        end
        codes.map { |code| _('%{key}: %{action}.') % {key: preferences.key_name(code), action: label} }
      end + %w[snap_left snap_right].flat_map do |action|
        keys.fetch(action).map do |code|
          _('%{key}: %{action}.') % {key: "Shift+#{preferences.key_name(code)}",
            action: action == 'snap_left' ? _('Turn left by 90 degrees') : _('Turn right by 90 degrees')}
        end
      end + [_('Mouse left or right: turn.'), _('Left mouse button: attack with the selected weapon.'),
        _('Right mouse button: reload the selected firearm.'), _('Mouse wheel up: select the previous weapon.'),
        _('Mouse wheel down: select the next weapon.'),
        _('Each visible opponent has a directional radar ping: in the front half up to 40 units away, or muffled behind you up to 10 units away.')]
    end
  end
end
