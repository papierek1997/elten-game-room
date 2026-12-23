# frozen_string_literal: true

module GameRoomPowerEmpires
  # Private Power Empires documents. The host returns the default both for a
  # missing file and for one it cannot parse. Only a missing file may start
  # empty; a damaged or locked one must never be replaced by the next save.
  module Storage
    class Unreadable < IOError; end
    # A plain JSON value, because hosts may copy the default.
    MISSING={'missing_power_empires_file'=>true}.freeze

    def self.read(program,path)
      root=program.read_json(path,default:MISSING.dup)
      # A writer may have created the file between the read and this check.
      root=program.read_json(path,default:MISSING.dup) if root==MISSING && exists?(program,path)
      return {} if root.nil?
      if root==MISSING
        raise Unreadable,path if exists?(program,path)
        return {}
      end
      raise Unreadable,path unless root.is_a?(Hash)
      root
    end

    def self.update(program,path)
      program.update_json(path,default:MISSING.dup) do |root|
        if root==MISSING
          raise Unreadable,path if exists?(program,path)
          root.clear
        end
        raise Unreadable,path unless root.is_a?(Hash)
        yield root
      end
    end

    def self.exists?(program,path)
      program.respond_to?(:data_path) && File.exist?(program.data_path(path))
    end
    private_class_method :exists?
  end
end
