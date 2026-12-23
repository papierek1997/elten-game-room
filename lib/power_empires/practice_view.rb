# frozen_string_literal: true
module GameRoomPowerEmpires
  # A presentation-only aid for the sole human in a bot match. It must never
  # update world visibility, scouting, orders, AI knowledge or random state.
  module LocalPracticeView
    def practice_allowed?; @authority.practice_allowed?(@login); end
    def practice_view?; @practice_view==true; end
    def set_practice_view(value)
      return false unless practice_allowed? && [true,false].include?(value)
      @practice_view=value
      true
    end
    def survey(s); @world.survey(@seat,s,omniscient:practice_view?); end
    def objects(s); @world.published_objects(@seat,s,omniscient:practice_view?); end
    def target_point(sector,id); @world.target_point(@seat,sector,id,omniscient:practice_view?); end
  end

  module RemotePracticeView
    def practice_allowed?; @practice_allowed==true && !observer?; end
    def practice_view?; @practice_view==true && practice_allowed?; end
    def set_practice_view(value)
      return false unless practice_allowed? && [true,false].include?(value)
      @practice_view=value
      clear_observation
      @next[:sector]=0.0
      true
    end
  end

  module PracticeMapMenu
    using GameRoomLocalization::Translations
    def practice_view?; @seat.respond_to?(:practice_view?) && @seat.practice_view?; end
    private
    def choose_practice_view
      return unless @seat.respond_to?(:practice_allowed?) && @seat.practice_allowed?
      labels=[_('Player view'),_('Full map')]
      choice=@choose.call(_('Map view'),labels)
      return unless [0,1].include?(choice) && @seat.set_practice_view(choice==1)
      clear_map_intent
      @soundscape&.quiet_ambient
      @soundscape&.change_sector
      refresh_cell
      @say.call(_('Map view: %{name}') % {name:labels[choice]})
    end
  end
end
