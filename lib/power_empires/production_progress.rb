# frozen_string_literal: true
module GameRoomPowerEmpires
  # Schedule only the next change of spoken tenth for an active job. There
  # is no per-frame scan of all buildings and no durable network message.
  module ProductionProgress
    private
    def resume_progress(id,kind,total,remaining)
      end_progress(id,kind)
      progress_tick([id,kind],@tick-total+remaining,total,@tick)
    end
    def start_progress(id,kind,start,duration)
      end_progress(id,kind)
      return unless duration.positive?
      key=[id,kind]
      # The ledger can reserve the next recruit in the same step. The last
      # and first clips of two jobs at one building must not play together.
      # Do not delay the new unit, or its next actual progress threshold.
      gap=@finished_progress[id]==start ? [2,(duration-1)/10].min : 0
      if gap.positive?
        schedule_progress(key,start,duration,start+gap)
      else
        progress_tick(key,start,duration,start)
      end
    end

    def end_progress(id,kind)
      key=[id,kind]
      due=@progress_jobs.delete(key)
      if due && (bucket=@progress_times[due])
        bucket.delete(key)
        @progress_times.delete(due) if bucket.empty?
      end
    end

    def advance_progress
      bucket=@progress_times.delete(@tick)
      return unless bucket
      bucket.each do |key,(start,duration)|
        @progress_jobs.delete(key)
        progress_tick(key,start,duration,@tick)
      end
    end

    def progress_tick(key,start,duration,now)
      unit=@entities[key[0]]
      return unless unit
      n=((now-start)*10/duration).clamp(0,10)
      # A visible neighbouring player hears the other actor. Selecting or
      # moving the cursor must never reveal work behind the fog of war.
      @public_seats.times do |seat|
        next unless visible?(seat,unit.sector) && perceived?(seat,unit)
        side=if seat==unit.seat
          :own
        elsif allied?(seat,unit.seat)
          :ally
        else
          :other
        end
        cue=Cues::COUNT_KEYS.fetch(side)[n]
        record_sound(seat,[unit.sector,cue,unit.plot])
      end
      if n==10
        @finished_progress[unit.id]=now
        return
      end
      schedule_progress(key,start,duration,start+((n+1)*duration+9)/10)
    end

    def schedule_progress(key,start,duration,due)
      (@progress_times[due]||={})[key]=[start,duration]
      @progress_jobs[key]=due
    end
  end
end
