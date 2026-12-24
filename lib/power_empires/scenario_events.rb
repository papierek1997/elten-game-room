# frozen_string_literal: true

module GameRoomPowerEmpires
  # Explicit map verbs only. A map does not contain Ruby to evaluate. Its
  # one-shot events remain attached to the chosen start (not the lobby seat).
  class ScenarioEvents
    attr_reader :goals
    def elimination_only?; @elimination_only; end
    def eliminated?(seat); @playing[seat]==false; end
    def retire(seat)
      @playing[seat]=false
      @wait[seat].clear
    end
    # The map tells this team to defeat every enemy, and an authored neutral
    # army still stands. The property of a player who surrendered belongs to
    # an added owner outside @playing and never counts here.
    def neutral_objective?(w,team)
      return false unless team
      seats=(0...@public_seats).select { |i| @playing[i] && w.team_for(i)==team }
      seats.any? do |seat|
        @wait[seat].any? { |condition,action| condition.first=='no_enemy_left' && action.first=='victory' } &&
          (@public_seats...@playing.size).any? { |i| @playing[i] && !w.allied?(i,seat) }
      end
    end
    def initialize(board,sides,public_seats)
      fallback=board.players.all? { |s| s[2].empty? } && board.neutrals.all? { |s| s[2].empty? } &&
        !board.id.include?('/')
      @standard=fallback
      @wait=sides.map { |s| s[2].dup }
      # Some ordinary skirmishes spell out elimination as map triggers,
      # including a neutral army that must also be defeated. Do not infer
      # a hopeless position for scenarios with objectives or reinforcements.
      @elimination_only=!board.id.include?('/') && (fallback || @wait.all? do |events|
        events.all? do |condition,action|
          condition.size==1 && action.size==1 &&
            ((%w[no_unit_left no_building_left].include?(condition.first) && action.first=='defeat') ||
             (%w[no_enemy_left no_enemy_player_left].include?(condition.first) && action.first=='victory'))
        end
      end)
      @goals=Array.new(sides.size) { {} }
      @playing=Array.new(sides.size,true)
      @public_seats=public_seats
      @clock=board.timer
    end
    def advance(w)
      if @standard
        # Keep the settlement objective. Isolated troops on an island must
        # not stall a finished skirmish. An armed tower can still defend.
        gone=@playing.each_index.select do |i|
          next false unless @playing[i]
          i<@public_seats ? w.settlement_lost?(i) : w.map_condition?(i,'no_unit_left',[])
        end
        gone.each { |i| @playing[i]=false; w.remove_side(i) }
        sides=(0...@public_seats).filter_map { |i| w.team_for(i) if @playing[i] }.uniq
        return sides.empty? ? :draw : (sides.one? ? sides.first : nil)
      end
      result=simultaneous_defeat(w)
      return result if result
      @wait.each_with_index do |events,seat|
        next unless @playing[seat]
        events.delete_if do |condition,action|
          next false unless @playing[seat]
          verb,*args=condition
          matched=case verb
          when 'timer' then w.tick>=Float(args.first)*@clock*4
          when 'no_enemy_left','no_enemy_player_left'
            limit=verb=='no_enemy_left' ? @playing.size : @public_seats
            (0...limit).none? { |i| @playing[i] && !w.allied?(i,seat) }
          else w.map_condition?(seat,verb,args)
          end
          next false unless matched
          op,*params=action
          case op
          when 'victory' then return w.team_for(seat)
          when 'defeat'
            @playing[seat]=false
            w.remove_side(seat)
            if seat<@public_seats && @playing.first(@public_seats).none?
              return @public_seats==1 ? 1 : :draw
            end
          when 'add_objective' then @goals[seat][params.first]=params.drop(1).map(&:to_i)
          when 'objective_complete'
            return w.team_for(seat) if @goals[seat].delete(params.first) && @goals[seat].empty?
          else w.map_instruction(seat,op,params)
          end
          true
        end
      end
      nil
    end

    private

    # Losses of one tick are simultaneous, whatever the order of the seats.
    # Otherwise the last of them would briefly be alone and win.
    def simultaneous_defeat(w)
      return if w.legacy_order_rules? || @public_seats<2
      lost=(0...@public_seats).select do |seat|
        @playing[seat] && @wait[seat].any? do |(verb,*args),(op,*)|
          op=='defeat' && %w[no_building_left no_unit_left].include?(verb) && w.map_condition?(seat,verb,args)
        end
      end
      return if lost.size<2
      lost.each { |seat| @playing[seat]=false }
      lost.each { |seat| w.remove_side(seat) }
      :draw if @playing.first(@public_seats).none?
    end
  end
  module MapEvents
    def legacy_order_rules?; !!@legacy_order_rules; end
    def map_condition?(seat,op,args)
      case op
      when 'no_unit_left' then @owned[seat].empty?
      when 'no_building_left' then @surviving[seat].zero?
      when 'has_entered'
        args.any? { |sq| @sites[@board.number(sq)].each_value.any? { |u| u.seat==seat && !u.aboard } }
      when 'has'
        count=1
        args.all? do |v|
          if /\A\d+\z/.match?(v)
            count=v.to_i; true
          else
            k=TechTree.kind(v)
            all=@owned[seat].each_value.count { |u| !u.unfinished && @tree.classes(u.kind).include?(k) }
            ok=all>=count
            count=1
            ok
          end
        end
      else raise ArgumentError,"unknown map condition: #{op}"
      end
    end
    def remove_side(seat)
      @owned[seat].values.each { |u| kill(u) if @entities.key?(u.id) }
    end
    def map_instruction(seat,op,args)
      case op
      when 'order'
        selection,actions=args
        square,n=@board.number('a1'),1
        selection.each do |v|
          if (s=@board.number(v))
            square,n=s,1
          elsif /\A\d+\z/.match?(v)
            n=v.to_i
          else
            route=actions.filter_map { |action| @board.number(action[1]) if action[0]=='go' }
            attack=actions.any? { |row| row[0]=='auto_attack' }
            @sites[square].each_value.select { |u| u.seat==seat && u.kind==TechTree.kind(v) }.first(n).each do |u|
              next if route.empty?
              set_order(u,[attack ? :advance : :move,route.first])
              u.waypoints=route.drop(1) if route.size>1
            end
            n=1
          end
        end
      when 'cut_scene' then (@narration ||= []) << args.map(&:to_i)
      when 'ai'
        require_relative 'commander'
        level=args.fetch(0).to_sym
        @scenario_ai[seat]=Commander.new(Seat.new(self,seat),difficulty:Commander::INTERVAL.key?(level) ? level : :normal,seed:seat+1,scripted:true)
      when 'faction' then @factions[seat]=args.fetch(0)
      else raise ArgumentError,"unknown map action: #{op}"
      end
    end
    def goals(seat); @scripts&.goals&.fetch(seat)&.values || []; end
    def take_narration; @narration&.shift(@narration.size) || []; end
    def original_board?; !!@board; end
    # Seats below this number are players; higher seats are neutral sides.
    def player_count; @public_seats; end
    def starting_effect(seat,kind,s)
      case kind
      when :holy_vision then sight_spell(seat,s,40)
      when :instant_death then (@death_fields||=[]) << [4,s]
      else raise ArgumentError,"unknown map effect: #{kind}"
      end
    end
    def update_map_effects
      @temporary_vision&.delete_if { |end_at,seat,s| end_at<=@tick && (visibility(seat,s,-1,:holy_vision); detector(seat,s,-1); true) }
      @death_fields&.delete_if do |end_at,s|
        @sites[s].values.each { |u| kill(u) if World::TROOPS.key?(u.kind) } if @tick==1
        end_at<=@tick
      end
    end
  end
end
