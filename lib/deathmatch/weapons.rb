require_relative 'professions'

module GameRoomDeathmatch
  module Weapons
    Definition = Struct.new(:id, :name, :damage, :range, :fire_interval, :reload_time,
      :magazine_size, :initial_ammo, :initial_clips, :pickup_clips, :fire_mode, :audio_id)

    # Seconds deliberately use the port's 16 ms/update approximation, not measured RTR time.
    UPDATE_SECONDS = 0.016
    DATA = [
      [0, 'MK-14', 7, 20, 10, 201, 50, 50, 4, 2, :auto, 'mk14'],
      [1, 'M-60', 11, 35, 6, 251, 70, 70, 2, 1, :auto, 'm60'],
      [2, 'SOSS-90', 20, 25, 24, 51, 5, 5, 20, 10, :semi, 'soss90'],
      [3, 'MG-4', 9, 33, 3, 31, 15, 15, 5, 5, :auto, 'mg4'],
      [4, 'Fists', 40, 5, 10, 101, -1, -1, -1, 0, :melee, 'fists'],
      [5, 'Doom-90', 25, 40, 31.25, 201, 50, 50, 9, 1, :semi, 'doom90'],
      [6, 'Shotgun', 30, 40, 45, 41, 2, 2, 25, 50, :semi, 'shotgun'],
      [7, 'MP-5', 15, 50, 6, 187.5, 25, 25, 3, 3, :auto, 'mp5'],
      [8, 'AK-47', 11, 45, 4, 93.75, 90, 90, 2, 1, :auto, 'ak47'],
      [9, 'Knife', 40, 5, 30, 26, -1, -1, -1, 0, :melee, 'knife'],
      [10, 'M16', 9, 40, 7, 251, 150, 150, 1, 1, :auto, 'm16'],
      [11, 'MJ420', 10, 40, 5, 101, 40, 40, 2, 1, :auto, 'mj420'],
      [12, 'Goliat', 15, 40, 8.125, 200, 100, 100, 3, 1, :auto, 'uncle_susi'],
      [13, 'Bow', 30, 40, 156.25, 0, 1, 30, 1, 10, :semi, 'bow'],
      [14, 'Revolver', 37, 25, 43.75, 156.25, 6, 6, 6, 3, :semi, 'revolver'],
      [15, 'Sniper rifle', 49, 70, 121.875, 268.75, 5, 5, 4, 3, :semi, 'sniper'],
      [16, 'Throwing knives', 40, 15, 37.5, 62.5, 5, 5, 3, 3, :semi, 'throwing_knives']
    ].map do |row|
      row[1].freeze
      row[4] *= UPDATE_SECONDS
      row[5] *= UPDATE_SECONDS
      row[11].freeze
      Definition.new(*row).freeze
    end.freeze
    SELECT_COMMANDS = DATA.to_h { |definition| ["weapon_select_#{definition.id}".freeze, definition.id] }.freeze
    KEY_SELECT_COMMANDS = SELECT_COMMANDS.select { |_name, id| id < 12 }.freeze

    def self.fetch(id)
      raise KeyError, "Unknown weapon ID: #{id.inspect}" unless id.is_a?(Integer) && id.between?(0, DATA.length - 1)
      DATA.fetch(id)
    end
  end

  class Inventory
    attr_reader :active_id, :owned_mask, :profession

    def initialize(profession = nil)
      @profession = profession
      @active_id = Professions.fetch(profession)[:start]
      @owned_mask = (1 << @active_id) | (1 << 4) | (1 << 9)
      @ammo = Weapons::DATA.map(&:initial_ammo)
      @clips = Weapons::DATA.map(&:initial_clips)
      @reloading = {}
    end

    def weapon
      Weapons.fetch(@active_id)
    end

    def ammo(id = @active_id)
      @ammo[id]
    end

    def ammo=(value)
      @ammo[@active_id] = value
    end

    def clips
      @clips[@active_id]
    end

    def clips=(value)
      @clips[@active_id] = value
    end

    def can_reload?
      @active_id != 13 && !@reloading.key?(@active_id) && weapon.fire_mode != :melee && clips > 1 && ammo < weapon.magazine_size
    end

    def start_reload
      return false unless can_reload?
      self.clips -= 1
      @reloading[@active_id] = true
      true
    end

    def finish_reload(id = @reloading.keys.first)
      return false unless @reloading.delete(id)
      @ammo[id] = Weapons.fetch(id).magazine_size
      true
    end

    def pickup(id)
      definition = Weapons.fetch(id)
      return :none if @profession && !Professions.allowed?(@profession, id)
      return :none if definition.fire_mode == :melee
      bit = 1 << id
      if (@owned_mask & bit).zero?
        @owned_mask |= bit
        :weapon
      else
        if id == 13
          @ammo[id] += definition.pickup_clips
        else
          @clips[id] += definition.pickup_clips * Professions.fetch(@profession)[:ammo]
        end
        :ammo
      end
    rescue KeyError
      :none
    end

    def owned?(id)
      id.is_a?(Integer) && id.between?(0, Weapons::DATA.length - 1) && (@owned_mask & (1 << id)) != 0
    end

    def select(id)
      return nil unless owned?(id)
      @active_id = id
    end

    def switch(direction)
      return nil unless direction.is_a?(Integer) && [-1, 1].include?(direction)
      loop do
        @active_id = (@active_id + direction) % Weapons::DATA.length
        return @active_id if (@owned_mask & (1 << @active_id)) != 0
      end
    end
  end
end
