# frozen_string_literal: true
module GameRoomRTS
  class TablePreparation
    def initialize(program,game); @program,@game=program,game; end
    def prepare(options)
      return options unless options['mode']=='campaign'
      require_relative 'campaign_screen'
      CampaignScreen.new(@program,game:@game,account:Session.name,speed:options.fetch('speed',1),rules: -> {
        @program.__send__(:show_game_rules,@game,options:options)
      }).show
      nil # A private solo campaign does not create a multiplayer room.
    end
  end
end
