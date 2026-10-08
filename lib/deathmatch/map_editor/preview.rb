require_relative 'labels'
require_relative '../audio'

module GameRoomDeathmatch
  module MapEditor
    class Preview
      include Labels
      attr_reader :sound

      def initialize(program)
        @program = program
      end

      def tile(token)
        asset = if token != '-1' && !(token.match?(/\A[0-9]+\z/) && token.to_i.between?(1, 36))
          'deathmatch_bump'
        else
          bank = token.to_i
          bank = 1 unless Audio::SURFACE_BANKS.include?(bank)
          bank = Audio::SURFACE_REMAP.fetch(bank, bank)
          "deathmatch_step_#{bank}_1"
        end
        play(asset)
      end

      def ambient(id)
        play("deathmatch_ambient_#{id}") if Audio::AMBIENT_IDS.include?(id)
      end

      def boundary
        play('deathmatch_boundary')
      end

      def door(label)
        label = 'default' unless Audio::DOOR_LABELS.include?(label)
        play("rtr_door_#{label}_open")
      end

      def play(asset)
        close
        return unless asset
        enabled = !@program.respond_to?(:game_room_sound_enabled?, true) || @program.send(:game_room_sound_enabled?, asset)
        volume = @program.respond_to?(:game_room_sound_volume, true) ? @program.send(:game_room_sound_volume, asset).to_f : 1.0
        return unless enabled && volume > 0
        @sound = @program.play_sound_from_asset(asset, volume: volume, sample: false, loop: false)
      end

      def close
        @sound&.close
        @sound = nil
      end
    end
  end
end
