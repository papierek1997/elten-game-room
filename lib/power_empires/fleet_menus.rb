# frozen_string_literal: true
require_relative '../game_room_localization'

module GameRoomPowerEmpires
  # Keep individual assignment descriptors in Controls for validation, but
  # present one entry rather than every passenger/position combination.
  module FleetMenus
    using GameRoomLocalization::Translations
    private
    def order_options
      options=@view.actions.reject { |c| c.first==:deck_assign }
      ships=options.find { |c| c.first==:deck_mode }&.last
      options<<[:deck_crew,nil,ships] if ships && !ships.empty?
      workers=@view.selection.all? { |r| World::WORKERS.include?(r[1]) }
      options.each_with_index.sort_by do |(op,target,_),i|
        guard=op==:embark && @seat.roster.any? { |r| r[0]==target && World::BUILDINGS.key?(r[1]) }
        [workers && guard ? 14 : Controls::ORDER_INDEX.fetch(op,9.8),i]
      end.map!(&:first)
    end

    def choose_deck_crew(choice)
      ships=choice.last
      index=ships.one? ? 0 : @choose.call(_('Firing-position crew'),ships.map { |id| own_label(id) })
      return unless index.is_a?(Integer) && index.between?(0,ships.size-1)
      ship=ships[index]
      loop do
        state=@seat.fleet_status(ship)
        return @say.call(_('That unit is no longer available.')) unless state && @view.selection.any? { |r| r[0]==ship }
        labels=2.times.map do |i|
          unit=state[:slots][i]&.first
          unit ? _('Position %{number}: %{unit}') % {number:i+1,unit:own_label(unit)} : _('Position %{number}: empty') % {number:i+1}
        end
        slot=@choose.call(_('Firing-position crew'),labels)
        return unless [0,1].include?(slot)
        return if choose_deck_passenger(ship,slot)
      end
    end

    def choose_deck_passenger(ship,slot)
      options=@view.actions.select { |c| c.first==:deck_assign && c[1].first==slot && c.last==[ship] }
      if options.empty?
        @say.call(_('No available passengers for this position.'))
        return false
      end
      index=@choose.call(_('Position %{number}') % {number:slot+1},options.map { |c| own_label(c[1].last) })
      return unless index.is_a?(Integer) && index.between?(0,options.size-1)
      # execute rechecks the exact passenger, slot and transport after the
      # dialog. A disembarked/dead passenger cannot become the next list row.
      choice=options[index]
      unless @view.actions.include?(choice)
        @say.call(_('That order is no longer available.'))
        return false
      end
      issue_order(choice)
      true
    end

    def confirm_wall_upgrade(choice)
      return true unless choice.first==:upgrade && choice[1]==:wall &&
        @seat.roster.any? { |r| r[1]==:earthwork && choice.last.include?(r[0]) }
      @confirm.call(_('The wall will also block passage for your troops.'))
    end
  end
end
