# frozen_string_literal: true

module GameRoomPowerEmpires
  # Priority before submission to ELTEN's native FIFO. All automatic speech
  # is noninterrupting; no speech-completion state or duration is guessed.
  module SpeechPriority
    OUTCOMES=%i[surrender eliminated defeat stalemate result].freeze
    FIRST_ATTACK_QUIET=240 # Sixty simulation seconds, independent of speed.

    def self.category(row)
      return :outcome if OUTCOMES.include?(row[1])
      return :first_attack if %i[attack under_attack siege_alert].include?(row[1]) && row[5]==true
      :ordinary
    end
  end
end
