# frozen_string_literal: true

module GameRoomPowerEmpires
  # Only these private files are copied. Even an empty new document is
  # authoritative, so a deleted checkpoint is never imported twice.
  module Storage
    LEGACY={
      'power-empires-campaign.json'=>'sound-rts-campaign.json',
      'power-empires-saved-missions.json'=>'sound-rts-saved-missions.json',
      'power_empires_presentation.json'=>'sound_rts_presentation.json'
    }.freeze
    def self.read(program,path)
      current=program.read_json(path,default:nil)
      return current unless current.nil?
      old=program.read_json(LEGACY.fetch(path),default:{})
      return {} unless old.is_a?(Hash) && !old.empty?
      # Keep the original for rollback. Concurrent first writes take precedence.
      program.update_json(path,default:old) { |doc| doc }
    end
  end
end
