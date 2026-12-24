# frozen_string_literal: true
require_relative '../game_room_localization'
require_relative 'battle_messages'

module GameRoomPowerEmpires
  module Results
    using GameRoomLocalization::Translations
    extend BattleMessages
    def self.text(values,acquisitions:nil)
      return unless values.is_a?(Array) && values.length==8
      text=_('%{trained} units trained, %{killed} enemies defeated, %{lost} units lost. Buildings completed: %{built}; lost: %{destroyed}. Gold: %{gold}; timber: %{wood}; stone: %{stone}.') %
        %i[trained built killed lost destroyed gold wood stone].zip(values).to_h
      return text unless acquisitions
      converted=acquisitions.fetch(:converted)
      raised=acquisitions.fetch(:resurrected)
      troop_names=->(counts) do
        names=counts.filter_map { |kind,n| unit_count(kind,n) if World::TROOPS.key?(kind) && n.positive? }
        names.empty? ? '0' : names.join(', ')
      end
      buildings=converted.sum { |kind,n| World::BUILDINGS.key?(kind) ? n : 0 }
      [text,
        _('Converted units: %{units}.') % {units:troop_names.call(converted)},
        _('Converted buildings: %{count}.') % {count:buildings},
        _('Resurrected units: %{units}.') % {units:troop_names.call(raised)}].join("\n")
    end
  end
end
