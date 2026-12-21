# frozen_string_literal: true

module GameRoomPowerEmpires
  # Private Power Empires documents. A missing or empty file reads as {}.
  module Storage
    def self.read(program,path)
      current=program.read_json(path,default:{})
      current.nil? ? {} : current
    end
  end
end
