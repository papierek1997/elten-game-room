# frozen_string_literal: true
require_relative '../game_room_ui'

module GameRoomPowerEmpires
  # Opening a result is automatic. Queue its complete text without cancelling
  # the last battle notice. Later focus/navigation is a deliberate native read.
  # Silent table attachment waits for the first active update, not a timer or
  # an estimated speech duration. Braille and native text navigation stay intact.
  class ResultReadout < GameRoomUI::HelpText
    def initialize(header, text:, announce:, spoken_text:nil)
      @announcement=spoken_text || [header,text].join("\n")
      @announce=announce
      super(header,type:EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine,text:text,quiet:true)
    end

    def focus(index=nil,count=nil,spk=true)
      if @announcement
        super(index,count,false)
        announce_once if spk
      else
        super
      end
    end

    def update
      announce_once
      super
    end

    # The table's existing foreground progress also calls this while chat is
    # focused. It must not be necessary to switch to the map to hear the result.
    def announce_once
      return unless @announcement
      text,@announcement=@announcement,nil
      @announce.call(text)
    end
  end
end
