require_relative 'specifications'
require_relative '../game_content'
require_relative '../game_room_localization'
require_relative '../deathmatch/mouse_input'
require_relative '../deathmatch/weapons'
require_relative '../deathmatch/preferences'
require_relative '../deathmatch/profession_surface'
require_relative '../deathmatch/aim_assist'
require_relative '../deathmatch/life_input'

module GameSurfaces
  using GameRoomLocalization::Translations


  class DeathmatchField < Button
    attr_accessor :on_input_clear, :heading_source, :target_source, :retained_target_source
    def input_tips=(tips); @customtips = tips; end

    SNAP_REPEAT_SPEED = 150 * 1.23
    SHIFT_KEYS = [0x10, 0xA0, 0xA1].freeze
    CONTROL_KEYS = [0x11, 0xA2, 0xA3].freeze
    MODIFIERS = [0x10, 0x11, 0x12, 0x5B, 0x5C].freeze
    STALE_MODIFIERS = {shift: SHIFT_KEYS, option: [0x12, 0xA4, 0xA5], command: [0x5B, 0x5C]}.freeze
    CHORD_NEUTRAL_KEYS = [0x01, 0x02, 0x04, 0x05, 0x06, 0x14, 0x90, 0x91].freeze


    def initialize(label)
      super(label)
      @clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      @aim = 0
      @keyboard_turn = GameRoomDeathmatch::KeyboardTurn.new
      @blocked, @down, @commands, @stale = [], [], [], []
      @controls = neutral_input
      apply_preferences(nil)
    end

    def apply_preferences(values)
      initialized = @bindings != nil
      normalized = GameRoomDeathmatch::Preferences.normalize(values)
      @bindings = normalized.fetch('keys')
      @keyboard_turn.configure(normalized)
      @fire_keys = @bindings.fetch('attack').dup
      @fire_keys << 0x11 if (CONTROL_KEYS - [0x11]).all? { |code| @fire_keys.include?(code) }
      @shift_keys = @bindings.fetch('reload') & SHIFT_KEYS
      @shift_keys << 0x10 if [0xA0, 0xA1].all? { |code| @shift_keys.include?(code) }
      @keys = (@bindings.values.flatten - SHIFT_KEYS + @fire_keys).uniq
      @motion_keys = @bindings.values_at('forward', 'backward', 'left', 'right', 'turn_left', 'turn_right').flatten.uniq
      @command_keys = %w[reload jump weapon_previous weapon_next ability_left ability_right].concat(GameRoomDeathmatch::Weapons::KEY_SELECT_COMMANDS.keys).to_h do |action|
        [action, @bindings.fetch(action) - SHIFT_KEYS]
      end.flat_map { |action, codes| codes.map { |code| [code, action] } }.to_h
      @snap_turns = {'snap_left' => -45, 'snap_right' => 45, 'quarter_left' => -90, 'quarter_right' => 90}.flat_map do |action, degrees|
        @bindings.fetch(action).map { |code| [code, degrees] }
      end.to_h
      @repeating_snaps = @bindings.fetch('snap_left') + @bindings.fetch('snap_right')
      @turn_around_keys = @bindings.fetch('turn_around')
      clear_input if initialized
    end

    def update
      super
      now = @clock.call
      down = @keys.select { |code| key_held?(code) }
      @blocked &= down
      STALE_MODIFIERS.each_value do |codes|
        @stale -= codes if codes.any? { |code| key_pressed?(code) || (respond_to?(:key_released?, true) && key_released?(code)) }
      end
      @stale.select! { |code| key_held?(code) }
      shift_reload = shift_tap?
      if (MODIFIERS - [0x10, 0x11]).any? { |code| live_key?(code) } || control_shortcut?
        snap = snapped_aim(now)
        @blocked |= down
        @controls = neutral_input
        @commands.clear
        @aim = 0
        @keyboard_turn.reset
      else
        continuing = (down & @down & @motion_keys) - @blocked
        continuing.reject! { |code| key_first_pressed?(code) || key_released?(code) }
        shift = SHIFT_KEYS.any? { |code| live_key?(code) }
        usable = down.reject do |code|
          allowed = continuing.include?(code) ? [:control, :shift] : [:control]
          @blocked.include?(code) || modified_press?(code, allowed: allowed)
        end
        usable &= continuing if shift
        @controls = {
          forward: axis(usable, @bindings.fetch('forward'), @bindings.fetch('backward')),
          strafe: axis(usable, @bindings.fetch('right'), @bindings.fetch('left')),
          turn: 0,
          fire: !shift && @fire_keys.any? { |code| usable.include?(code) || fresh_press?(code, allowed: [:control]) }
        }
        turns = shift ? usable : usable | @keys.select { |code| fresh_press?(code, allowed: [:control]) }
        direction = axis(turns, @bindings.fetch('turn_right'), @bindings.fetch('turn_left'))
        update_turn(direction, now)
        snap = snapped_aim(now)
        @command_keys.each do |code, name|
          allowed = name == 'jump' ? [:control] : []
          @commands << name if fresh_press?(code, allowed: allowed) && @commands.length < 8
        end
        @commands << 'reload' if shift_reload && @commands.length < 8
        @blocked |= down - continuing if shift
      end
      @aim += snap
      @snapped = true unless snap.zero?
      @down = down
    end

    def take_input
      commands, @commands = @commands, []
      result = @controls.merge(commands: commands, aim: @aim.remainder(360))
      @aim = 0
      @controls = @controls.merge(fire: false) unless @down.intersect?(@fire_keys)
      result
    end

    def take_snap
      snapped, @snapped = @snapped, false
      snapped == true
    end

    def input_time
      @clock.call
    end

    def modifiers_held?
      MODIFIERS.any? { |code| live_key?(code) }
    end

    def clear_input(retain_mouse: false)
      @blocked = @keys.select { |code| key_held?(code) }
      @on_input_clear&.call unless retain_mouse
      @down = @blocked.dup
      @commands.clear
      @aim, @snap_hold, @shift_tap, @snapped = 0, nil, nil, false
      @keyboard_turn.reset
      @stale = STALE_MODIFIERS.values.flatten.select { |code| key_held?(code) }
      @shift_down = SHIFT_KEYS.any? { |code| key_held?(code) }
      @controls = neutral_input
    end

    def focus(*args, **options)
      clear_input
      super
    end

    def blur
      clear_input
      super if defined?(super)
    end

    def key_processed(key)
      name = key.to_s.sub(/\Akey_/, '')
      code = {'up' => 0x26, 'down' => 0x28, 'left' => 0x25, 'right' => 0x27,
        'space' => 0x20, 'minus' => 0xBD}.fetch(name) do
        GameRoomDeathmatch::Preferences::KEY_NAMES.key(name) || (name.length == 1 ? name.upcase.ord : nil)
      end
      @keys.include?(code) || super
    end

    private

    def neutral_input
      {forward: 0, strafe: 0, turn: 0, fire: false}
    end

    def axis(keys, positive, negative)
      (keys.intersect?(positive) ? 1 : 0) - (keys.intersect?(negative) ? 1 : 0)
    end

    def update_turn(direction, now)
      heading = (@heading_source&.call || 0.0) + @aim
      @aim += @keyboard_turn.update(direction, now, heading, retain: @retained_target_source, &@target_source)
    end

    def snapped_aim(now)
      total = 0
      @snap_turns.each do |code, degrees|
        next unless @repeating_snaps.include?(code) && fresh_press?(code, allowed: [:shift, :control])
        value = live_key?(0x10) || modifier_at_press?(code, :shift) ? degrees * 2 : degrees
        @snap_hold = [code, value, now + value.abs / SNAP_REPEAT_SPEED]
        total += value
      end
      @snap_hold = nil if (MODIFIERS - [0x10, 0x11]).any? { |code| live_key?(code) } || control_shortcut?
      total += repeated_snap(now)
      @snap_turns.each do |code, degrees|
        next if @repeating_snaps.include?(code) || !fresh_press?(code, allowed: [:control])
        total += cardinal_delta((@heading_source&.call || 0) + @aim + total, degrees <=> 0)
      end
      @turn_around_keys.each { |code| total += 180 if fresh_press?(code, allowed: [:control]) }
      total
    end

    def cardinal_delta(heading, direction)
      heading %= 360.0
      nearest = (heading / 90.0).round * 90
      target = if (heading - nearest).abs <= 0.5
        nearest + direction * 90
      elsif direction > 0
        (heading / 90.0).ceil * 90
      else
        (heading / 90.0).floor * 90
      end
      target - heading
    end

    def repeated_snap(now)
      return 0 unless @snap_hold
      code, degrees, due = @snap_hold
      unless key_held?(code)
        @snap_hold = nil
        return 0
      end
      interval = degrees.abs / SNAP_REPEAT_SPEED
      total = 0
      2.times do
        break if now < due
        total += degrees
        due += interval
      end
      due = now + interval if now >= due
      @snap_hold = [code, degrees, due]
      total
    end

    def shift_tap?
      held = SHIFT_KEYS.any? { |code| key_held?(code) }
      pressed = @shift_keys.any? { |code| key_first_pressed?(code) || (key_released?(code) && key_held?(code)) }
      neutral = SHIFT_KEYS + CHORD_NEUTRAL_KEYS
      other = (1..255).any? { |code| !neutral.include?(code) && key_first_pressed?(code) }
      other ||= CONTROL_KEYS.any? { |code| key_held?(code) }
      other ||= @shift_keys.any? { |code| modified_press?(code, allowed: [:shift]) } if pressed
      @shift_tap = true if pressed
      @shift_tap = false if other
      tapped = !held && (@shift_down || pressed) && @shift_tap == true
      @shift_tap = nil unless held
      @shift_down = held
      tapped
    end

    def control_shortcut?
      return false unless CONTROL_KEYS.any? { |code| key_held?(code) || key_pressed?(code) }
      allowed = @keys - @command_keys.reject { |_, name| name == 'jump' }.keys + SHIFT_KEYS + CONTROL_KEYS + CHORD_NEUTRAL_KEYS
      (1..255).any? { |code| !allowed.include?(code) && key_pressed?(code) }
    end

    def live_key?(code)
      key_held?(code) && !@stale.include?(code)
    end

    def fresh_press?(code, allowed: [])
      key_pressed?(code) && !@down.include?(code) && !@blocked.include?(code) && !modified_press?(code, allowed: allowed)
    end

    def modified_press?(code, allowed: [])
      ([:shift, :control, :option, :command] - allowed).any? { |modifier| modifier_at_press?(code, modifier) }
    end

    def modifier_at_press?(code, modifier)
      return false if STALE_MODIFIERS.fetch(modifier, []).intersect?(@stale)
      respond_to?(:keyboard_modifier_held_when_pressed?, true) && keyboard_modifier_held_when_pressed?(code, modifier)
    end
  end

  class DeathmatchSurface
    include ActionEmitter
    include GameRoomDeathmatch::ProfessionSurface
    include GameRoomDeathmatch::LifeInput
    HEADING_HOLD = 1.0
    attr_reader :spec, :snapshot
    attr_accessor :on_deathmatch_command

    def _(source); GameRoomContent.utf8(super(source)); end

    def initialize(spec, state: {})
      @spec = spec
      @aim_assist = GameRoomDeathmatch::AimAssist.new
      @mouse = GameRoomDeathmatch::MouseInput.new
      @field = DeathmatchField.new(spec.header)
      @field.on_input_clear = -> { @mouse.clear }
      @field.heading_source = -> { predicted_heading }
      @field.target_source = ->(heading) { @status.to_s.empty? ? @aim_assist.target(heading) : nil }
      @field.retained_target_source = ->(heading, target) do
        @status.to_s.empty? ? @aim_assist.target(heading, retain_jumping_target: target) : nil
      end
      @default_tips = [
        _('W: move forward.'), _('Up arrow: move forward.'),
        _('S: move backward.'), _('Down arrow: move backward.'),
        _('A: step left.'), _('D: step right.'),
        _('J: turn left.'), _('Left arrow: turn left.'),
        _('L: turn right.'), _('Right arrow: turn right.'),
        _('U: turn left by 45 degrees.'), _('O: turn right by 45 degrees.'),
        _('Shift+U: turn left by 90 degrees.'), _('Shift+O: turn right by 90 degrees.'),
        _('Q: turn to the previous cardinal direction (anticlockwise).'), _('E: turn to the next cardinal direction (clockwise).'), _(',: turn around by 180 degrees.'),
        _('K: attack with the selected weapon.'), _('Left Ctrl: attack with the selected weapon.'),
        _('Right Ctrl: attack with the selected weapon.'), _('Space: jump.'),
        _('Mouse left or right: turn.'), _('Left mouse button: attack with the selected weapon.'),
        _('R: reload the selected firearm.'), _('Left Shift: reload the selected firearm.'),
        _('Right Shift: reload the selected firearm.'), _('Right mouse button: reload the selected firearm.'),
        _('Mouse wheel up: select the previous weapon.'), _('Mouse wheel down: select the next weapon.'),
        _('[: select the previous weapon.'), _(']: select the next weapon.'),
        _('1: select MK-14.'), _('2: select M-60.'), _('3: select SOSS-90.'), _('4: select MG-4.'),
        _('5: select Fists.'), _('6: select Doom-90.'), _('7: select Shotgun.'), _('8: select MP-5.'),
        _('9: select AK-47.'), _('0: select Knife.'), _('-: select M16.'), _('=: select MJ420.'),
        _('Each visible opponent has a directional radar ping: in the front half up to 40 units away, or muffled behind you up to 10 units away.')]
      @default_tips.each { |tip| @field.add_tip(tip) }
      @status = spec.finished ? _('Game over.') : _('Connecting the match.')
      prepare_profession_choice
      if spec.can_join
        @join = Button.new(_('Join game'))
        @join.on(:press) { @on_deathmatch_command&.call('join') }
      end
    end

    def fields; [@choice || @field, @join].compact; end
    def state; {}; end

    def apply_preferences(values)
      preferences = GameRoomDeathmatch::Preferences
      keys = preferences.normalize(values).fetch('keys')
      @field.apply_preferences(values)
      if @spec.respond_to?(:professions)
        @field.input_tips = profession_tips(values)
        return
      end
      if keys == preferences.default_keys
        @field.input_tips = @default_tips.dup
      else
        tips = keys.flat_map do |action, codes|
          codes.map { |code| _('%{key}: %{action}.') % {key: preferences.key_name(code), action: preferences.label(action)} }
        end
        %w[snap_left snap_right].each do |action|
          keys.fetch(action).each do |code|
            tips << _('%{key}: %{action}.') % {key: "Shift+#{preferences.key_name(code)}",
              action: action == 'snap_left' ? _('Turn left by 90 degrees') : _('Turn right by 90 degrees')}
          end
        end
        @field.input_tips = tips + [
          _('Mouse left or right: turn.'), _('Left mouse button: attack with the selected weapon.'),
          _('Right mouse button: reload the selected firearm.'), _('Mouse wheel up: select the previous weapon.'),
          _('Mouse wheel down: select the next weapon.'),
          _('Each visible opponent has a directional radar ping: in the front half up to 40 units away, or muffled behind you up to 10 units away.')]
      end
    end

    def reusable_for?(spec)
      spec.is_a?(DeathmatchSpec) && spec.game_id == @spec.game_id &&
        profession_view_identity(spec) == profession_view_identity(@spec) &&
        spec.viewer == @spec.viewer && spec.can_join == @spec.can_join
    end

    def update_spec(spec)
      if spec.round != @spec.round
        @snapshot = @inventory = @locator_ready_at = nil
        clear_input
      end
      @spec = spec
      @status = _('Game over.') if spec.finished
      self
    end
    def present(snapshot, status)
      @mouse.discard if !player_alive? && snapshot && @spec.viewer && snapshot['p'][@spec.viewer][3] > 0
      @snapshot, @status = snapshot, @spec.finished ? _('Game over.') : status
      @aim_assist.update(snapshot, viewer: @spec.viewer, teams: @spec.teams)
      announce_inventory
      announce_poison
      clear_input(retain_mouse: true) unless player_alive?
    end
    def clear_input(retain_mouse: false)
      @heading = @heading_at = nil
      @field.clear_input(retain_mouse: retain_mouse)
    end
    def deactivate_input; @inactive = true; clear_input; end
    def activate_input; @inactive = false; clear_input; end

    def aim_map=(map)
      @aim_assist.map = map
    end

    def aim_approximate=(value)
      @aim_assist.approximate = value
    end

    def aim_snapshot
      heading = predicted_heading
      return @snapshot unless heading
      players = @snapshot['p'].dup
      players[@spec.viewer] = players[@spec.viewer].dup
      players[@spec.viewer][2] = heading
      @snapshot.merge('p' => players)
    end

    def input_selected?(form)
      player_alive? && mouse_selected?(form)
    end

    def input_active?(form)
      input_selected?(form) && (!defined?($activecontrols) || !$activecontrols.is_a?(Array) || $activecontrols.include?(@field))
    end

    def input(form)
      return idle_input(form) unless input_active?(form)
      controls = @field.take_input
      snapped = @field.take_snap
      mouse = @mouse.sample(active: input_active?(form) && !@field.modifiers_held?)
      aim = (controls[:aim] + mouse[:aim]).remainder(360)
      announce_heading(aim, snapped)
      controls.merge(aim: aim, fire: controls[:fire] || mouse[:fire],
        commands: profession_commands(controls[:commands] + mouse.fetch(:commands, [])))
    end

    def handle_command(command, _payload = {})
      player = @snapshot && @spec.viewer != nil && @snapshot['p'][@spec.viewer]
      text = case command
      when 'progression'
        @on_deathmatch_command&.call('progression')
      when 'scores'
        scores_text
      when 'health'
        if player && @spec.respond_to?(:professions)
          profession_health(player)
        elsif player && @spec.lives
          lives = @spec.lives[@spec.viewer]
          _('%{health} health. Lives left: %{lives}.') % {health: lives.zero? ? 0 : player[3], lives: lives}
        else
          player ? (_('%{health} health.') % {health: player[3]}) : @status
        end
      when 'team_health'
        return false unless @spec.teams && @spec.viewer != nil
        team_health_text(player)
      when 'ammo'
        player ? ammunition_text(player) : @status
      when 'weapon'
        player && player.length == 15 ? weapon_name(player[12]) : @status
      when 'coordinates', 'position'
        player ? (_('%{x}, %{y}, your position.') % {x: player[0].round, y: player[1].round}) : @status
      when 'facing', 'direction'
        player ? (_('Facing %{degrees} degrees. North is 0, east is 90.') % {degrees: player[2].round}) : @status
      when 'targets', 'opponent'
        nearest_target(player)
      when 'status', 'server'
        @status
      when 'hrtf'
        case @on_deathmatch_command&.call('hrtf')
        when :on then _('3D sound on.')
        when :off then _('3D sound off.')
        else _('3D sound is not available in this version of ELTEN.')
        end
      when 'join'
        return false unless @spec.can_join
        @on_deathmatch_command&.call('join')
        return true
      else
        return false
      end
      speak(text)
      true
    end

    private

    def team_health_text(player)
      return @status unless @status.to_s.empty?
      return _('Waiting for the host.') unless player && @snapshot['p'].length == @spec.players.length && @snapshot['p'].all?
      seats = active_seats.select do |seat|
        seat != @spec.viewer && @spec.teams[seat] == @spec.teams[@spec.viewer]
      end
      living, dead = seats.partition { |seat| @snapshot['p'][seat][3] > 0 }
      living.sort_by! do |seat|
        row = @snapshot['p'][seat]
        [(row[0] - player[0])**2 + (row[1] - player[1])**2, seat]
      end
      messages = living.map do |seat|
        _('%{player} %{health}.') % {player: GameRoomContent.utf8(@spec.players[seat]), health: @snapshot['p'][seat][3]}
      end
      messages.concat(dead.map { |seat| _('%{player} respawning.') % {player: GameRoomContent.utf8(@spec.players[seat])} })
      messages << (_('You %{health}.') % {health: player[3]})
      messages.join(' ')
    end

    def scores_text
      if @spec.hill_scores
        return active_seats.map { |seat| _('%{player}: %{points} of 120 zone points.') %
          {player: profession_player_name(seat), points: @spec.hill_scores[seat]} }.join(' ')
      end
      if @spec.lives
        return active_seats.map do |seat|
          _('%{player}: %{rounds} rounds won, %{lives} lives left.') % {
            player: profession_player_name(seat), rounds: @spec.round_scores[seat], lives: @spec.lives[seat]}
        end.join(' ')
      end
      return team_scores_text if @spec.teams
      active_seats.map do |seat|
        _('%{player}: %{kills} kills, %{deaths} deaths.') % {
          player: profession_player_name(seat), kills: @spec.scores[seat], deaths: @spec.deaths[seat] }
      end.join(' ')
    end

    def team_scores_text
      @spec.teams.uniq.sort.map do |team|
        seats = active_seats.select { |seat| @spec.teams[seat] == team }
        count = seats.sum { |seat| @spec.scores[seat].to_i }
        n_('%{team}: %{players}, %{count} kill.', '%{team}: %{players}, %{count} kills.', count) % {
          team: _('Team %{team}') % {team: team + 1}, count: count,
          players: seats.map { |seat| profession_player_name(seat) }.join(', ') }
      end.join(' ')
    end

    def announce_heading(aim, snapped)
      heading = predicted_heading
      return unless heading
      unless aim.zero?
        @heading, @heading_at = (heading + aim) % 360.0, @field.input_time
        @heading_life = @snapshot['p'][@spec.viewer][9]
      end
      speak(compass_direction(@heading || heading)) if snapped
    end

    def predicted_heading
      row = @snapshot && @spec.viewer != nil && @snapshot['p'][@spec.viewer]
      return @heading = @heading_at = nil unless row && row[3] > 0
      now = @field.input_time
      # The wire angle is rounded. Once it agrees with our prediction, do not
      # introduce a second, artificial turn when the prediction timeout ends.
      # A different server heading still corrects us within HEADING_HOLD.
      confirmed = @heading && (row[2] == @heading || row[2] == @heading.round(GameRoomDeathmatch::Engine::WIRE_PRECISION) % 360)
      @heading = nil unless @heading_at && @heading_life == row[9] && now >= @heading_at &&
        (confirmed || now - @heading_at <= HEADING_HOLD)
      @heading || row[2]
    end

    def compass_direction(angle)
      [_('North.'), _('North-east.'), _('East.'), _('South-east.'), _('South.'), _('South-west.'), _('West.'),
        _('North-west.')][(angle / 45.0).round % 8]
    end

    def weapon_name(id)
      case id
      when 4 then _('Fists')
      when 6 then _('Shotgun')
      when 9 then _('Knife')
      when 13 then _('Bow')
      when 14 then _('Revolver')
      when 15 then _('Sniper rifle')
      when 16 then _('Throwing knives')
      else GameRoomDeathmatch::Weapons.fetch(id).name
      end
    end

    def ammunition_text(player)
      return _('No ammunition required.') if player[4] == -1
      return _('Ammunition: %{ammo}.') % {ammo: player[4]} unless player.length == 15
      n_('%{ammo} ammunition, %{clips} magazine.', '%{ammo} ammunition, %{clips} magazines.', player[13]) % {
        ammo: player[4], clips: player[13] }
    end

    def weapon_ammunition_text(player)
      return _('Ammunition: %{ammo}.') % {ammo: player[4]} unless player.length == 15
      name = weapon_name(player[12])
      return _('%{weapon}. No ammunition required.') % {weapon: name} if player[4] == -1
      n_('%{weapon}. %{ammo} ammunition, %{clips} clip.', '%{weapon}. %{ammo} ammunition, %{clips} clips.', player[13]) % {
        weapon: name, ammo: player[4], clips: player[13] }
    end

    def announce_inventory
      row = @snapshot && !@spec.viewer.nil? && @snapshot['p'][@spec.viewer]
      previous = @inventory
      @inventory = row && row.length == 15 && row[3] > 0 ? [row[12], row[14], row[9], @spec.viewer, @spec.players.dup] : nil
      return unless previous && @inventory && previous[2..4] == @inventory[2..4] && @status.to_s.empty?
      messages = []
      if previous[0] != @inventory[0] && @on_deathmatch_command&.call('weapon_name_switch', row[12]) != true
        messages << weapon_ammunition_text(row)
      end
      gained = @inventory[1] & ~previous[1]
      GameRoomDeathmatch::Weapons::DATA.each_index do |id|
        next if gained[id] != 1 || @on_deathmatch_command&.call('weapon_name', id) == true
        messages << (_('Weapon acquired: %{weapon}.') % {weapon: weapon_name(id)})
      end
      speak(messages.join(' ')) unless messages.empty?
    end

    def nearest_target(player)
      return @status unless player
      now = @field.input_time
      if @locator_ready_at && now < @locator_ready_at
        seconds = (@locator_ready_at - now).ceil
        return n_('Locator available in %{seconds} second.', 'Locator available in %{seconds} seconds.', seconds) % {seconds: seconds}
      end
      teams = @spec.teams
      candidates = @snapshot['p'].each_with_index.select do |row, seat|
        seat != @spec.viewer && active_seats.include?(seat) && row[3] > 0 && (!@spec.lives || @spec.lives[seat] > 0) &&
          !(teams && teams[seat] == teams[@spec.viewer])
      end
      row, seat = candidates.min_by { |other, _| (other[0] - player[0])**2 + (other[1] - player[1])**2 }
      return _('No living opponents nearby.') unless row
      @on_deathmatch_command&.call('locate', seat)
      distance = Math.hypot(row[0] - player[0], row[1] - player[1]).round
      text = n_('%{player}: %{distance} metre.', '%{player}: %{distance} metres.', distance) % {
        player: GameRoomContent.utf8(@spec.players[seat]), distance: distance }
      @locator_ready_at = now + 15.0
      text
    end

    def player_alive?
      return false if @spec.viewer && !active_seats.include?(@spec.viewer)
      return false if @spec.lives && @spec.viewer && @spec.lives[@spec.viewer].zero?
      row = @snapshot && @spec.viewer != nil && @snapshot['p'][@spec.viewer]
      !row || row[3] > 0
    end

    def active_seats
      @spec.players.each_index.select { |seat| !@spec.active || @spec.active[seat] }
    end
  end
end
