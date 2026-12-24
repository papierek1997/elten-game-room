# frozen_string_literal: true

require_relative 'tech_tree'
require_relative 'development'
require_relative 'research_pause'

module GameRoomPowerEmpires
  # Gold, timber, housing and logical ticks. A tick is 250 ms of game time,
  # not an ELTEN input frame. Balancing lives here, not in the bot or menu.
  module Training
    UNITS=%i[worker infantry archer rider catapult air_transport gunship dragon mage priest necromancer boat
      destroyer battleship submarine dark_archer zombie skeleton stone_golem peon grunt].to_h do |k|
      cost,ticks=TechTree.price_and_time(k)
      row=[cost[0].to_i,cost[1].to_i,TechTree.rule_for(k).property(k,'food_cost',0).to_i,ticks]
      row<<cost[2] if cost[2]
      [k,row.freeze]
    end.freeze
    BUILDINGS = {
      hall: [:worker], keep: [:worker], castle: [:worker], barracks: [:infantry, :archer, :rider],
      workshop: [:catapult, :air_transport, :gunship], lair: [:dragon], tower: [:mage,:stone_golem],
      temple: [:priest], crypt: [:necromancer], shipyard: [:boat, :destroyer, :battleship, :submarine],
      great_hall:[:peon],orc_barracks:[:grunt]
    }.transform_values(&:freeze).freeze
  end

  # One ledger per seat. The simulation alone calls it. Successful jobs
  # reserve exactly once; shortages are woken by actual resource/cap changes.
  # The presentation and the bot are readers, not alternate producers.
  class Production
    include ResearchPause
    Factory = Struct.new(:type, :repeat, :paid, :due, :blocked, :rally, :pending)
    Research = Struct.new(:kind)
    RESEARCH=Development::TECH.keys.to_h { |k| [k,Research.new(k).freeze] }.freeze
    PRICES=Training::UNITS.merge(Development::TECH.to_h { |k,(_,g,w,t)| [RESEARCH.fetch(k),[g,w,0,t].freeze] }).freeze
    LEGACY_SUBMARINE_PRICE=PRICES.fetch(:submarine).dup.tap { |price| price[2]=1 }.freeze
    def legacy_submarine_price!
      @legacy_submarine_price=true
    end
    def price_for(kind)
      @legacy_submarine_price && kind==:submarine ? LEGACY_SUBMARINE_PRICE : PRICES.fetch(kind)
    end
    FACILITIES=(Training::BUILDINGS.keys+Development::TECH.values.map(&:first)).uniq.freeze
    QUEUE_LIMIT=10
    attr_reader :gold, :wood, :stone, :capacity, :occupied, :reserved, :now
    attr_reader :limit

    def initialize(gold:, wood:, capacity:, occupied: 0, stone:0, limit:nil)
      values = [gold, wood, capacity, occupied, stone]
      raise ArgumentError unless values.all? { |x| x.is_a?(Integer) && x >= 0 }
      @gold, @wood, @capacity, @occupied = values
      @stone,@limit,@provided=stone,limit,capacity
      @capacity=[@provided,limit].min if limit
      @now = @reserved = 0
      @factories, @due, @waiting = {}, {}, {}
      @paused_research,@resume_research={},{}
      @upgrade_holds={}
      # Repairs charge thousandths of the authored resource, not one timber
      # for every mouse/clock tick. Ordinary orders and the UI use whole units.
      @change=[0,0,0]
    end

    def add(id, type, rally:)
      return false unless FACILITIES.include?(type) && !@factories.key?(id)
      @factories[id] = Factory.new(type, nil, nil, nil, nil, rally, [])
      true
    end

    # All queued orders are prepaid. Automatic repetition is only an intent.
    def recoverable_resources
      total=[@gold,@wood,@stone]
      add=lambda do |job|
        g,w,_,_,s=PRICES.fetch(job)
        total[0]+=g
        total[1]+=w
        total[2]+=s.to_i
      end
      @factories.each_value do |f|
        add.call(f.paid) if f.paid
        f.pending.each(&add)
      end
      @paused_research.each_value { |job,_| add.call(job) }
      total
    end

    def active_order(id)
      f=@factories[id]
      return paused_order(id) if f && !f.paid && @paused_research.key?(id)
      job=f && (f.paid || f.pending.first || f.repeat)
      job ? (job.is_a?(Research) ? [:research,job.kind,research_queue(id)] : [:train,job,recruitment(f),f.paid,nil,research_queue(id)]) : paused_order(id)
    end

    # This is a count summary, not a reordered production queue. Include
    # the active recruit once; unbounded automatic repetition has no count.
    def recruitment(factory)
      ([factory.paid]+factory.pending).each_with_object({}) do |job,counts|
        counts[job]=counts.fetch(job,0)+1 if job && !job.is_a?(Research)
      end.to_a
    end
    private :recruitment

    def status(id)
      f = @factories[id]
      return unless f
      lab=f.paid.is_a?(Research)
      { building: f.type, repeat: f.repeat, training: (f.paid unless lab), research: (f.paid.kind if lab),
        cancel_research: (f.pending.last || f.paid).is_a?(Research),remaining: f.due && f.due - @now,
        blocked: f.blocked, rally: f.rally, queued: f.pending.size,
        queue:f.pending.map { |job| job.is_a?(Research) ? [:research,job.kind] : [:train,job] },
        recruitment:recruitment(f),
        paused_research:@paused_research[id]&.first&.kind,paused_remaining:@paused_research[id]&.last,
        resuming:!!@resume_research[id] }
    end

    def rally(id, sector)
      return false unless (f = @factories[id])
      f.rally = sector
      true
    end

    def order(id, type)
      f = @factories[id]
      return false unless f && Training::BUILDINGS[f.type]&.include?(type)
      return true if f.repeat == type
      f.repeat = type
      attempt(id, f) unless f.paid
      true
    end

    # A normal SoundRTS order buys one recruit. Only the recruit currently
    # being trained occupies housing; waiting orders have already been paid.
    def order_once(id,type)
      f=@factories[id]
      return :unavailable unless f && Training::BUILDINGS[f.type]&.include?(type)
      return :prerequisite if @available && !@available.call(f.type,type)
      enqueue(id,f,type)
    end

    def research(id,type)
      f=@factories[id]
      return :unavailable unless f && Development::TECH[type]&.first==f.type
      enqueue(id,f,RESEARCH.fetch(type))
    end

    def enqueue(id,f,type)
      return :queue_full if f.pending.size + (f.paid ? 1 : 0) + (@paused_research.key?(id) ? 1 : 0) >= QUEUE_LIMIT
      gold,wood,food,_,stone=price_for(type)
      return :housing if food.positive? && !f.paid && f.pending.empty? && @occupied+@reserved+food>@capacity
      return :resources unless spend(gold,wood,stone || 0)
      f.pending << type
      attempt(id,f) unless f.paid
      :ok
    end
    private :enqueue

    def stop(id)
      return false unless (f = @factories[id])
      f.repeat=nil
      if f.pending.empty?
        f.blocked=nil
        @waiting.delete(id)
      end
      true # The already paid unit still finishes.
    end

    # Cancel the last paid item. Stopping repetition alone does not refund
    # the active item; destroying or losing the building never refunds it.
    def cancel(id,research:false)
      return false unless (f = @factories[id])
      return true if research && !(f.pending.last || f.paid).is_a?(Research) && discard_paused_research(id,refund:true)
      return false unless (f.pending.last || f.paid).is_a?(Research)==research
      if (kind=f.pending.pop)
        @on_job&.call(id,@now,nil,kind,false)
        gold,wood,_,_,stone=PRICES.fetch(kind)
        if f.pending.empty? && !f.repeat
          f.blocked=nil
          @waiting.delete(id)
        end
        deposit(gold,wood,stone || 0)
        return true
      end
      stop(id) unless research
      discard_paid(id, f, refund: true)
      true
    end

    def destroy(id)
      return false unless (f = @factories.delete(id))
      @upgrade_holds.delete(id)
      discard_paused_research(id,refund:false)
      @waiting.delete(id)
      f.pending.each { |kind| @on_job&.call(id,@now,nil,kind,false) }
      discard_paid(id, f, refund: false)
      true
    end

    def spend(gold, wood, stone=0)
      return false unless [gold, wood,stone].all? { |v| v.is_a?(Integer) && v >= 0 }
      return false if gold > @gold || wood > @wood || stone>@stone
      @gold -= gold
      @wood -= wood
      @stone -= stone
      true
    end

    def affords_parts?(cost)
      cost[0]<=@gold*1000+@change[0] && cost[1]<=@wood*1000+@change[1] && cost[2]<=@stone*1000+@change[2]
    end
    def spend_parts(cost)
      return false unless affords_parts?(cost)
      totals=[@gold,@wood,@stone]
      totals.each_index do |i|
        whole,fraction=(@change[i]-cost[i]).divmod(1000)
        totals[i]+=whole
        @change[i]=fraction
      end
      @gold,@wood,@stone=totals
      true
    end

    def deposit(gold, wood, stone=0)
      raise ArgumentError unless [gold, wood,stone].all? { |v| v.is_a?(Integer) && v >= 0 }
      @gold += gold
      @wood += wood
      @stone+=stone
      wake unless gold.zero? && wood.zero? && stone.zero?
    end

    def change_capacity(delta)
      raise ArgumentError unless delta.is_a?(Integer) && @provided + delta >= 0
      @provided+=delta
      @capacity=@limit ? [@provided,@limit].min : @provided
      wake if delta.positive?
    end

    # Already paid recruits keep their places. Growth takes only free space.
    def reserve_growth(extra)
      raise ArgumentError unless extra.is_a?(Integer) && extra.positive?
      return false if @occupied+@reserved+extra>@capacity
      @occupied+=extra
      true
    end

    def release_unit(food)
      raise ArgumentError unless food.is_a?(Integer) && food.between?(0, @occupied)
      @occupied -= food
      wake if food.positive?
    end
    # A converted, resurrected or summoned unit is already present. Its
    # arrival may pause further births but must not cancel a paid recruit.
    def receive_unit(food)
      raise ArgumentError unless food.is_a?(Integer) && food>=0
      @occupied+=food
    end

    # The world supplies availability at the time of reservation. The
    # predicate is never consulted on empty ticks or for an already paid job.
    def availability(&predicate)
      @available=predicate
      wake
    end
    def prerequisites_changed; wake; end
    def on_job(&block); @on_job=block; end
    # Keep already paid recruits and the rally point across building upgrades.
    def retype(id,type)
      @factories.fetch(id).type=type if @factories.key?(id)
    end
    def legacy_resumption!; @legacy_resumption=true; end
    def hold_upgrade(id,hold)
      return unless (f=@factories[id])
      if hold
        @upgrade_holds[id]=true
      else
        @upgrade_holds.delete(id)
        @waiting[id]=true if f.repeat || !f.pending.empty? || @resume_research[id]
        wake
      end
    end
    def advance
      @now += 1
      bucket = @due.delete(@now)
      return [] unless bucket
      completed = []
      bucket.each_key do |id|
        f = @factories.fetch(id)
        kind = f.paid
        food = price_for(kind)[2]
        @reserved -= food
        @occupied += food
        f.paid = f.due = nil
        completed << [id, kind, f.rally]
        # A newly free producer goes behind those already waiting for funds.
        @waiting[id] = true if f.repeat || !f.pending.empty? || @resume_research[id]
      end
      wake
      completed
    end

    private

    def discard_paid(id, f, refund:)
      return unless f.paid
      @on_job&.call(id,@now,nil,f.paid,true)
      gold, wood, food, _, stone = price_for(f.paid)
      bucket = @due.fetch(f.due)
      bucket.delete(id)
      @due.delete(f.due) if bucket.empty?
      @reserved -= food
      @gold += gold if refund
      @wood += wood if refund
      @stone += stone if stone && refund
      f.due = f.paid = nil
      @waiting[id]=true if (f.repeat || !@legacy_resumption && @resume_research[id]) && @factories.key?(id)
      wake
    end

    def wake
      # Only remove existing entries during iteration. A blocked factory
      # stays in insertion order; no allocations on ticks without a deadline.
      @waiting.each_key { |id| attempt(id, @factories.fetch(id)) }
    end

    def attempt(id, f)
      return if f.paid
      return if @upgrade_holds[id]
      return resume_paid_research(id,f) if @resume_research[id]
      prepaid=@paused_research.key?(id) ? f.pending.find { |job| !job.is_a?(Research) } : f.pending.first
      kind=prepaid || f.repeat
      return if kind.nil?
      gold, wood, food, time, stone = price_for(kind)
      f.blocked = if !prepaid && @available && !@available.call(f.type,kind)
        :prerequisite
      elsif food.positive? && @occupied + @reserved + food > @capacity
        :housing
      elsif !prepaid && @gold < gold
        :gold
      elsif !prepaid && @wood < wood
        :wood
      elsif !prepaid && stone && @stone < stone
        :stone
      end
      if f.blocked
        @waiting[id] = true
        return
      end
      @waiting.delete(id)
      if prepaid
        f.pending.delete_at(f.pending.index(prepaid))
      else
        spend(gold,wood,stone || 0)
      end
      @reserved += food
      f.paid, f.due = kind, @now + time
      (@due[f.due] ||= {})[id] = true
      @on_job&.call(id,@now,time,kind,true)
    end
  end
end
