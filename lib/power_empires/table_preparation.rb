# frozen_string_literal: true
module GameRoomPowerEmpires
  class TablePreparation
    def initialize(program,game); @program,@game=program,game; end
    def prepare(options)
      if options['mode']=='design'
        require_relative 'map_editor'
        MapEditor.new(@program,account:Session.name,speed:options.fetch('speed',1)).show
        return nil
      end
      return options unless options['mode']=='campaign'
      require_relative 'campaign_screen'
      CampaignScreen.new(@program,game:@game,account:Session.name,speed:options.fetch('speed',1),rules: -> {
        @program.__send__(:show_game_rules,@game,options:options)
      }).show
      nil # A private solo campaign does not create a multiplayer room.
    end
  end
end
