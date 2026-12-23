# encoding: UTF-8
# frozen_string_literal: true
require_relative 'map_index'
require_relative '../game_room_localization'

module GameRoomPowerEmpires
  # Only the small menu index loads at table creation. Keep save/network IDs
  # independent of the friendly title and of the viewer's language.
  module MapCatalog
    using GameRoomLocalization::Translations
    DEFAULT='jl7'
    module_function
    def title(id)
      case id
      when 'jl1' then _('The narrow frontier')
      when 'jl2' then _('The inner roads')
      when 'jl3' then _('The outer roads')
      when 'jl4' then _('The stone quarry')
      when 'jl5' then _('Between the seas')
      when 'jl6' then _('Across the ocean')
      when 'jl7' then _('The tidal marsh')
      when 'jl8' then _('The forest crossing')
      when 'b1' then _('Square dance')
      when 'b2' then _('Gold rush')
      when 'bs1' then _('The frontier')
      when 'bs2' then _('Fierce encounters')
      when 'ce1' then _('Destruction')
      when 'ce2' then _('Dragon battle')
      when 'ce4' then _('The long line')
      when 'ce5' then _('Black cross')
      when 'cw1' then _('Shadows of war')
      when 'js5' then _('Strategic positions')
      when 'js6' then _('The block breakers')
      when 'js7' then _('The hunt for El Dorado')
      when 'js8' then _('The mage menagerie')
      when 'js9' then _('At death’s door')
      when 'js10' then _('Shifting alliances')
      when 'js12' then _('Galactic warriors')
      when 'js13' then _('Warriors of the universe')
      when 'kel1' then _('Showdown')
      when 'kel3' then _('The square')
      when 'pm4' then _('Knight wars')
      when 'pm6' then _('The gauntlet')
      when 'sg1' then _('Uneasy allies')
      when 'swk1' then _('Four distant empires')
      when 'swk2a' then _('Close combat')
      when 'swk2b' then _('The central supplies')
      when 'swk2c' then _('Dragons and catapults')
      when 'onj1' then _('Onj’s stronghold')
      else
        family=id[/\A[a-z]+/]
        n=id[/\d+/].to_i
        name=case family
        when 'js' then n<=4 ? _('Collision %{number}') : _('Symes battlefield %{number}')
        when 'z' then _('Zombie planet %{number}')
        when 'sg' then _('Monster siege %{number}')
        when 'can' then _('Canne’s lands %{number}')
        when 'pra' then _('Pragma battlefield %{number}')
        when 'qc' then _('Quentin’s lands %{number}')
        when 'kel' then _('Kelvin’s battlefield %{number}')
        when 'm' then _('Settlers’ country %{number}')
        when 'mb' then _('Marches %{number}')
        when 'pm' then _('The expedition %{number}')
        when 'ce' then _('The arena %{number}')
        else raise KeyError, "unknown battlefield: #{id}"
        end
        name % {number:family=='sg' ? n-1 : n}
      end
    end
    def choices(max_seats)
      token=GameRoomLocalization.cache_token
      return @choices if @token.equal?(token) && @capacity==max_seats
      pairs=OriginalLayouts::SEATS.filter_map do |id,(minimum,maximum)|
        next if minimum>max_seats || maximum<2
        label=_('%{map} (%{players})') % {map:title(id),players:[minimum,[maximum,max_seats].min].uniq.join('–')}
        [id,label]
      end.sort_by { |id,label| [id==DEFAULT ? 0 : 1,label.downcase] }
      @token,@capacity,@choices=token,max_seats,pairs.each(&:freeze).freeze
      @choices
    end
  end
end
