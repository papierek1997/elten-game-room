require_relative '../game_surfaces/specifications'

module GameRoomDeathmatch
  class ProfessionSpec < GameSurfaces::DeathmatchSpec
    attr_reader :professions, :profession_entries

    def initialize(professions:, profession_entries:, **options)
      super(**options)
      @professions, @profession_entries = professions.dup, profession_entries.dup
    end

    def choosing?
      !viewer.nil? && !finished && professions[viewer].nil?
    end

    def ==(other)
      super && other.is_a?(ProfessionSpec) && professions == other.professions &&
        profession_entries == other.profession_entries
    end

    alias eql? ==

    def hash
      [super, professions, profession_entries].hash
    end
  end
end
