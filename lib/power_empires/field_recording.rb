# frozen_string_literal: true
require_relative '../recordings/document'

module GameRoomPowerEmpires
  module FieldRecording
    def self.start(program,game,players,viewer,from_start,clock)
      return unless program.respond_to?(:create_game_recording)
      capture=program.create_game_recording(game,players:players,options:{},viewer:viewer,complete_start:from_start,clock:clock,context:-> { {} })
      capture&.field('start')
      capture
    rescue IOError,SystemCallError,GameRoomRecordings::Unavailable => error
      Log.warning("Power Empires replay unavailable: #{error.class}") if defined?(Log)
      nil # A failure to record must never cancel the battle.
    end
  end
end

