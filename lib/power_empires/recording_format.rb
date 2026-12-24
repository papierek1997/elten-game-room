# frozen_string_literal: true
require_relative 'cues'

module GameRoomPowerEmpires
  # Audio as perceived by the listener: never load asset paths or player
  # orders from a shared recording, nor disclose units behind the fog.
  module RecordingFormat
    module_function
    def finite(v,min,max); v.is_a?(Numeric) && v.finite? && v.between?(min,max); end
    def xy(p); p.is_a?(Array) && p.size==2 && p.all? { |n| finite(n,-128,128) }; end
    def key?(v); v.is_a?(Integer) && v.between?(1,10_000_000); end
    def validate(rows,duration,complete_end=false)
      prior=0; active={}
      rows.each_with_index do |row,i|
        d=row['data'] if row.is_a?(Hash)
        raise GameRoomRecordings::Invalid,'Invalid battlefield event' unless row.is_a?(Hash) && row.keys.sort==%w[data kind t] &&
          row['kind']=='field' && row['t'].is_a?(Integer) && row['t'].between?(prior,duration) && d.is_a?(Hash)
        prior=row['t']
        good=case d['op']
        when 'start' then d.size==1 && i.zero?
        when 'end' then d.size==1 && i==rows.size-1
        when 'voice' then d.keys.sort==%w[op text] && GameRoomRecordings::Document.text?(d['text'],4096)
        when 'drop'
          active.delete(d['key']); key?(d['key']) && d.size==2
        when 'sound'
          keys=d.keys.sort
          plain=keys==%w[gain id op pan xy]
          shifted=keys==%w[gain id op pan semitones xy] && d['semitones'].is_a?(Integer) &&
            Cues::COUNT_SHIFTS_BY_ID[d['id']]&.include?(d['semitones'])
          (plain || shifted) && Cues::RECORDING_IDS.include?(d['id']) && finite(d['pan'],-1,1) &&
            finite(d['gain'],0,4) && (d['xy'].nil? || xy(d['xy']))
        when 'ambient'
          active[d['key']]=true
          d.keys.sort==%w[gain id key loop op start xy] && active.size<=64 && key?(d['key']) && Cues::RECORDING_IDS.include?(d['id']) &&
            finite(d['gain'],0,4) && xy(d['xy']) && [true,false].include?(d['loop']) && [true,false].include?(d['start'])
        end
        raise GameRoomRecordings::Invalid,'Unknown or invalid battlefield event' unless good
      end
      raise GameRoomRecordings::Invalid,'Missing battlefield start' unless rows.first&.dig('data','op')=='start'
      raise GameRoomRecordings::Invalid,'Missing battlefield end' if complete_end && rows.last.dig('data','op')!='end'
    end
  end
end
