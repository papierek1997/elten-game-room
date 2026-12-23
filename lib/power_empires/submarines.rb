# frozen_string_literal: true

module GameRoomPowerEmpires
  # Changing depth runs alongside navigation and combat. Only a fully
  # submerged boat is concealed. A nil state means it is under water.
  module Submarines
    DEPTH_TICKS=8
    LOCKED_ORDERS=%i[board_wait unload deliver shuttle].freeze

    # Older recordings charged one place, including the starting fleet.
    # Rebuild the footprint of any preplaced destroyers before the first tick.
    def legacy_coastal_rules!
      raise ArgumentError,'battle already running' unless @tick.zero?
      return if @legacy_coastal_rules
      ships=@entities.values.select { |u| u.kind==:destroyer && !u.aboard }
      ships.each { |u| visibility(u.seat,u.sector,-1,u.kind) }
      @legacy_coastal_rules=true
      ships.each { |u| visibility(u.seat,u.sector,1,u.kind) }
      @economies.each(&:legacy_submarine_price!)
      @entities.each_value do |u|
        next unless u.kind==:submarine
        @economies[u.seat].release_unit(u.places-1)
        u.legacy_submarine_places=1
      end
    end

    # A scenario may already have destroyers on the map at tick zero.
    def legacy_submarine_rules!
      raise ArgumentError,'battle already running' unless @tick.zero?
      @legacy_submarines=true
      @destroyer_sonar=nil
    end

    private

    def accessible_deck?(ship)
      # Older journals recorded their refusal under the rules without a deck.
      @legacy_submarines || ship.kind!=:submarine || ship.depth_state==:surfaced
    end

    def submarine_order(ships,action,target)
      return :invalid unless target.nil?
      return :unavailable if @legacy_submarines
      return :selection unless ships.all? { |u| u.kind==:submarine }
      dive=action==:submerge
      locked=ships.any? do |u|
        @depth_changes.key?(u.id) || @boarding&.key?(u.id) || LOCKED_ORDERS.include?(u.order&.first)
      end
      return :submarine_busy if locked
      return :unavailable unless ships.all? { |u| dive ? u.depth_state==:surfaced : u.depth_state.nil? }
      ships.each { |u| start_depth_change(u,dive ? :diving : :surfacing) }
      :ok
    end

    # A queued order that finds the vessel at the wanted depth is complete.
    def depth_reached?(ship,action)
      return false unless ship.kind==:submarine
      action==:surface && ship.depth_state==:surfaced || action==:submerge && ship.depth_state.nil?
    end

    def start_depth_change(ship,state)
      ship.depth_state=state
      @depth_changes[ship.id]=@tick+DEPTH_TICKS
      @sector_dirty[ship.sector]=true
      @roster_versions[ship.seat]+=1
    end

    def advance_submarines
      @depth_changes.delete_if do |id,due|
        next false if @tick<due
        ship=@entities.fetch(id)
        ship.depth_state=ship.depth_state==:diving ? nil : :surfaced
        @sector_dirty[ship.sector]=true
        @roster_versions[ship.seat]+=1
        true
      end
    end

    def rescue_submarine_passengers(ship)
      shore=map.adjacent(ship.sector).find { |s| shore_between?(ship.sector,s) && at_boarding_shore?(ship,s) }
      return unless shore
      dx,dy=unit_crossing(shore,ship.sector)
      cargo=@passengers.fetch(ship.id)
      aboard=cargo.size
      spots=free_landings(shore,:land,origin:Terrain.point(dx*48,dy*48),maximum:cargo.size)
      # One draw per passenger, regardless of occupied places. The dedicated
      # random stream leaves combat rolls unchanged and replays identically.
      cargo.delete_if do |id,_|
        next false unless @rescue_random.rand(2).zero? && !spots.empty?
        rider=@entities.fetch(id)
        land_passenger(ship,rider,shore,spots.shift)
        # The deserted vessel carried the deadline for everybody aboard.
        @desertions[id] ||= @tick+1200 if !@legacy_order_rules && abandoned?(rider)
        true
      end
      notice(ship.seat,:rescued,shore,[aboard-cargo.size,aboard])
    end
  end
end
