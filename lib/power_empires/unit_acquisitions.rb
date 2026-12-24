# frozen_string_literal: true

module GameRoomPowerEmpires
  # Count successful ownership changes and resurrections, independently of
  # recruitment and kills. Mission journals reconstruct these counters by
  # replaying the same orders. Storage is bounded by seats and entity kinds.
  module UnitAcquisitions
    def unit_acquisitions(seat)
      return unless valid_seat?(seat)
      values=@unit_acquisitions && @unit_acquisitions[seat]
      {converted:values&.fetch(:converted,{}).to_h.dup,
        resurrected:values&.fetch(:resurrected,{}).to_h.dup}
    end

    private
    def record_unit_acquisition(seat,kind,action)
      @unit_acquisitions ||= {}
      counters=(@unit_acquisitions[seat] ||= {})
      kinds=(counters[action] ||= {})
      kinds[kind]=kinds.fetch(kind,0)+1
    end
  end
end
