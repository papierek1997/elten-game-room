# frozen_string_literal: true
require_relative '../game_room_localization'
module GameRoomPowerEmpires
  # Counts are spoken as a phrase in each language, never a translated noun
  # with an English plural ending or a number appended to a unit identifier.
  module BattleMessages
    using GameRoomLocalization::Translations
    def secured_sector_text(place,counts,defended:false)
      text=defended ? _('%{place} defended. Total neutralized: %{units}.') : _('%{place} secured. Total neutralized: %{units}.')
      text % {place:place,units:neutralized_names(counts)}
    end
    def neutralized_names(counts)
      Array(counts).filter_map do |kind,count|
        type=kind.to_sym if kind.respond_to?(:to_sym)
        next unless count.is_a?(Integer) && count.positive?
        if World::TROOPS.key?(type)
          unit_count(type,count)
        elsif World::BUILDINGS.key?(type)
          _('%{building}: %{count}') % {building:label(type),count:count}
        end
      end.join(', ')
    end
    private
    def recruitment_text(rows,current)
      counts=Array(rows).filter_map do |kind,count|
        type=kind.to_sym if kind.respond_to?(:to_sym)
        [type,count] if World::TROOPS.key?(type) && count.is_a?(Integer) && count.positive?
      end
      return if counts.empty?
      text=_('Recruitment: %{units}') % {units:counts.map { |kind,count| unit_count(kind,count) }.join(', ')}
      text+='. '+(_('Currently: %{unit}') % {unit:label(current.to_sym)}) if counts.size>1 && current
      text
    end

    def unit_count(kind,count)
      text=case kind
      when :worker then n_('%{count} worker','%{count} workers',count)
      when :infantry then n_('%{count} infantry soldier','%{count} infantry soldiers',count)
      when :archer then n_('%{count} archer','%{count} archers',count)
      when :rider then n_('%{count} rider','%{count} riders',count)
      when :catapult then n_('%{count} catapult','%{count} catapults',count)
      when :air_transport then n_('%{count} air transport','%{count} air transports',count)
      when :gunship then n_('%{count} gunship','%{count} gunships',count)
      when :dragon then n_('%{count} dragon','%{count} dragons',count)
      when :mage then n_('%{count} mage','%{count} mages',count)
      when :priest then n_('%{count} priest','%{count} priests',count)
      when :necromancer then n_('%{count} necromancer','%{count} necromancers',count)
      when :boat then n_('%{count} transport boat','%{count} transport boats',count)
      when :destroyer then n_('%{count} destroyer','%{count} destroyers',count)
      when :battleship then n_('%{count} battleship','%{count} battleships',count)
      when :submarine then n_('%{count} submarine','%{count} submarines',count)
      when :dark_archer then n_('%{count} dark archer','%{count} dark archers',count)
      when :stone_golem then n_('%{count} stone golem','%{count} stone golems',count)
      when :zombie then n_('%{count} zombie','%{count} zombies',count)
      when :skeleton then n_('%{count} skeleton','%{count} skeletons',count)
      when :peon then n_('%{count} orc worker','%{count} orc workers',count)
      when :grunt then n_('%{count} orc warrior','%{count} orc warriors',count)
      else raise KeyError,"unknown counted troop: #{kind.inspect}"
      end
      text % {count:count}
    end
  end
end
