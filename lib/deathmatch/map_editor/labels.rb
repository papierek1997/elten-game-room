require_relative '../../game_room_localization'
require_relative '../../game_content'

module GameRoomDeathmatch
  module MapEditor
    module Labels
      using GameRoomLocalization::Translations
      def _(text); GameRoomContent.utf8(GameRoomLocalization.translate(text)); end

      def tile_label(token)
        return _('Plain floor / unused (-1)') if token == '-1'
        return _('Wall (0)') if token == '0'
        return _('Surface %{id}') % {id: token.to_i} if token.match?(/\A[0-9]+\z/) && token.to_i.between?(1, 36)
        _('Unknown tile: %{id}') % {id: GameRoomContent.utf8(token)}
      end

      def error_text(error)
        messages = {
          file_too_large: _('Map files must not exceed 32 MiB.'),
          invalid_map: _('This file is not a losslessly supported RTR map.'),
          entity_limit: _('A map may contain at most 10000 objects.'),
          coordinates: _('Coordinates must be whole numbers inside the map.'),
          dimensions: _('Width and height must be whole numbers from 1 to 1001.'),
          name: _('Enter a nonempty map name without line breaks.'),
          loot: _('The extra item count must be a whole number from 0 to %{max}.') % {max: Presents::MAX_SLOTS},
          tile: _('Choose an available tile.'), ambient: _('Choose an available ambient sound.'),
          markers_missing: _('Set both rectangle corners with 1 and 2 first.'),
          resize_loss: _('Shrinking the map requires confirmation.'),
          path: _('Maps can only be saved in the local map directory.')
        }
        return messages.fetch(error.code) if error.is_a?(Error)
        _('The map operation failed: %{reason}') % {reason: GameRoomContent.utf8(error.message)}
      end

      def cell_text(document, x, y)
        objects = document.entities_at(x, y).map do |entry|
          label = GameRoomContent.utf8(entry[:label])
          case entry[:category]
          when 6 then _('Door: %{name}') % {name: label}
          when 4 then _('Ambient: %{name}') % {name: label}
          else _('Object %{category}: %{name}') % {category: entry[:category], name: label}
          end
        end
        text = _('X %{x}, Y %{y}. %{tile}.') % {x: x, y: y, tile: tile_label(document.tile_at(x, y))}
        objects.empty? ? text : text + ' ' + objects.join('; ')
      end
    end
  end
end
