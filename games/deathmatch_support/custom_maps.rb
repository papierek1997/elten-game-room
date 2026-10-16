require_relative '../../lib/deathmatch/custom_maps'

module GameRoomGames
  module DeathmatchCustomMaps
    using GameRoomLocalization::Translations

    def option_editor_game(program:, initial_options: nil, creating_table: false)
      copy = dup
      entries = creating_table ? local_map_entries(program) : []
      copy.instance_variable_set(:@local_custom_map_ids, entries.map(&:id).freeze)
      if initial_options && GameRoomDeathmatch::CustomMaps.custom?(initial_options['map'])
        entry = map_entry_from_options(initial_options)
        entries << entry unless entries.any? { |item| item.id == entry.id }
      end
      copy.instance_variable_set(:@custom_map_entries, entries.freeze)
      copy
    end

    def normalize_options(values)
      source = values.is_a?(Hash) ? values.transform_keys(&:to_s) : {}
      result = super(source)
      return result if result['mode'] == 'hill'
      return result unless GameRoomDeathmatch::CustomMaps.custom?(source['map'])
      result['map'] = source['map']
      key = GameRoomSessionContent::OPTION_KEY
      reference = GameRoomSessionContent::REFERENCE_KEY
      entry = @custom_map_entries.to_a.find { |item| item.id == source['map'] }
      result[key] = source.key?(key) ? source[key] : entry&.payload
      result[reference] = source[reference] if source.key?(reference)
      result
    end

    def effective_option_definitions(selected = {})
      definitions = super
      if selected.is_a?(Hash) && selected['mode'] != 'hill' && GameRoomDeathmatch::CustomMaps.custom?(selected['map'])
        definition = definitions.find { |item| item.key == 'map' }
        unless definition.choices.any? { |choice| choice.value == selected['map'] }
          definition.choices = definition.choices + [custom_map_choice(map_entry_from_options(selected))]
        end
      end
      definitions
    end

    def options_error(options, player_count: nil)
      error = super
      return error if error || !GameRoomDeathmatch::CustomMaps.custom?(options['map'])
      entry = @custom_map_entries.to_a.find { |item| item.id == options['map'] }
      return custom_map_error(entry.error) if entry&.error
      GameRoomDeathmatch::CustomMaps.resolve(options)
      nil
    rescue GameRoomDeathmatch::CustomMaps::Error => error
      custom_map_error(error.message)
    end

    def custom_map_error(code)
      case code
      when 'bytes'
        _('This map is too complex for online play. Its compressed data must not exceed %{bytes} bytes.') %
          {bytes: GameRoomDeathmatch::CustomMaps::MAX_COMPRESSED_BYTES}
      when 'cells'
        _('Maps for online play must not exceed %{cells} cells.') % {cells: GameRoomDeathmatch::CustomMaps::MAX_CELLS}
      when 'doors'
        _('This map has too many doors for online play. The limit is %{count}, including unused (-1) tiles.') %
          {count: GameRoomDeathmatch::CustomMaps::MAX_DOORS}
      else
        _('This custom map is missing, damaged or has fewer than eight valid spawn positions. Choose another map or create a new table.')
      end
    end

    def client_start_error(session)
      error = super
      return error if error
      options = options_from_json(session['options'])
      options_error(options) if GameRoomDeathmatch::CustomMaps.custom?(options['map'])
    end

    private

    def map_choices
      super + @custom_map_entries.to_a.map do |entry|
        custom_map_choice(entry, local: @local_custom_map_ids.to_a.include?(entry.id))
      end
    end

    def custom_map_choice(entry, local: false)
      name = GameRoomContent.utf8(entry.name)
      if local || !entry.error
        template = local ? _('%{map} (my map)') : _('%{map} (custom map)')
        name = GameRoomContent.utf8(template) % {map: name}
      end
      label = if entry.error
        name
      elsif entry.minimum == entry.maximum
        GameRoomContent.utf8(_('%{map}, recommended for %{count} players')) % {map: name, count: entry.minimum}
      else
        GameRoomContent.utf8(_('%{map}, recommended for %{min} to %{max} players')) %
          {map: name, min: entry.minimum, max: entry.maximum}
      end
      OptionChoice.new(value: entry.id, label: label)
    end

    def map_entry_from_options(options)
      key = [options['map'], options[GameRoomSessionContent::OPTION_KEY]]
      return describe_custom_map(options) unless key.all? { |item| item.is_a?(String) } && key.last.bytesize <= GameRoomSessionContent::MAX_BYTES
      return @custom_map_description.last if @custom_map_description&.first == key
      entry = describe_custom_map(options)
      entry.each_pair { |name, value| entry[name] = value.dup.freeze if value.is_a?(String) }
      @custom_map_description = [key.map { |item| item.dup.freeze }.freeze, entry.freeze]
      entry
    end

    def describe_custom_map(options)
      GameRoomDeathmatch::CustomMaps.describe(options['map'], options[GameRoomSessionContent::OPTION_KEY])
    rescue GameRoomDeathmatch::CustomMaps::Error
      payload = options[GameRoomSessionContent::OPTION_KEY]
      name = payload.nil? ? _('Custom map') : _('Unavailable custom map')
      GameRoomDeathmatch::CustomMaps::Entry.new(id: options['map'], name: name, payload: payload, error: 'invalid')
    end

    def local_map_entries(program)
      require_relative '../../lib/deathmatch/map_editor/storage'
      storage = GameRoomDeathmatch::MapEditor::Storage.new(program)
      storage.paths.map do |path|
        begin
          GameRoomDeathmatch::CustomMaps.build(storage.load(path).serialize)
        rescue ArgumentError, IOError, SystemCallError
          GameRoomDeathmatch::CustomMaps::Entry.new(id: 'custom:' + Digest::SHA256.hexdigest(path)[0, 32],
            name: File.basename(path, '.dat'), minimum: 2, maximum: 8, error: 'invalid')
        end
      end.uniq(&:id)
    end
  end
end
