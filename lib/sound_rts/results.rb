# frozen_string_literal: true
require_relative '../game_room_localization'

module GameRoomRTS
  module Results
    using GameRoomLocalization::Translations
    def self.text(values)
      return unless values.is_a?(Array) && values.length==8
      _('%{trained} units trained, %{killed} enemies defeated, %{lost} units lost. Buildings completed: %{built}; lost: %{destroyed}. Gold: %{gold}; timber: %{wood}; stone: %{stone}.') %
        %i[trained built killed lost destroyed gold wood stone].zip(values).to_h
    end
  end
end
