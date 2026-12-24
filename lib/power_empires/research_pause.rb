# frozen_string_literal: true
module GameRoomPowerEmpires
  module ResearchPause
    def pause_research(id)
      f=@factories[id]
      return false unless f && f.paid.is_a?(self.class::Research) && !@paused_research.key?(id)
      @paused_research[id]=[f.paid,f.due-@now]
      bucket=@due.fetch(f.due)
      bucket.delete(id)
      @due.delete(f.due) if bucket.empty?
      @on_pause&.call(id,f.paid.kind,true)
      f.paid=f.due=nil
      @waiting[id]=true if f.repeat || !f.pending.empty?
      wake
      true
    end

    def resume_research(id)
      f=@factories[id]
      return false unless f && @paused_research.key?(id)
      # Finish an already active recruit; research resumes before later orders.
      @resume_research[id]=true
      @waiting[id]=true unless f.paid
      wake unless f.paid
      true
    end

    def on_pause(&block); @on_pause=block; end
    def research_queue(id)
      f=@factories[id]
      return [] unless f
      [f.paid,@paused_research[id]&.first,*f.pending].filter_map { |job| job.kind if job.is_a?(self.class::Research) }
    end
    def paused_order(id)
      item=@paused_research[id]
      [:paused_research,item.first.kind,research_queue(id)] if item
    end
    def busy?(id); !!@factories[id]&.paid; end
    def production_pending?(id)
      f=@factories[id]
      f && (f.paid || f.repeat || !f.pending.empty? || @resume_research[id])
    end

    private
    def resume_paid_research(id,f)
      job,remaining=@paused_research.delete(id)
      @resume_research.delete(id)
      @waiting.delete(id)
      f.paid,f.due,f.blocked=job,@now+remaining,nil
      (@due[f.due]||={})[id]=true
      @on_pause&.call(id,job.kind,false)
      @on_job&.call(id,@now,remaining,job,true)
    end

    def discard_paused_research(id,refund:)
      item=@paused_research.delete(id)
      return false unless item
      @resume_research.delete(id)
      @on_job&.call(id,@now,nil,item.first,true)
      g,w,_,_,s=self.class::PRICES.fetch(item.first)
      deposit(g,w,s || 0) if refund
      true
    end
  end
end
