# frozen_string_literal: true
require 'json'
require 'digest'
require 'base64'
require_relative '../table_control'
require_relative 'match'
require_relative 'scenarios'
require_relative 'commander'
require_relative 'practice_view'
require_relative 'participant_observation'

module GameRoomPowerEmpires
  # Keep semantic orders, never 4 world positions per second per unit. The
  # journal is private to the simulation owner. A successor must already be
  # the owner reported by LiveSessions before seeing even its first byte.
  class HostedMatch
    LIMIT=2*1024*1024
    # Versions 5/6 retain human orders; deterministic computer decisions are
    # regenerated and checked against a streaming SHA-256 digest. The same
    # memory, wire and replay-clock limits still apply. Version 6 uses the
    # revised development planner; version 5 keeps its original decisions.
    # Version 7 adds arrival-based foundations and automatic repair triage.
    # Version 8 chooses deposits and depots by the available hauling route.
    # Version 12 resumes interrupted gathering and ends safe worker retreats.
    # Version 22 restores the guarded-deposit planner (strategy 12).
    # Version 24 is the first stable journal of strategy 13. Test builds
    # wrote 23 with several different planners, so 23 is always refused.
    # Version 25 adds destroyer sonar and submarine transport and surfacing.
    # Version 26 changes submarine housing and destroyer coastal combat.
    # Version 27 schedules landings in waves. Strategy 14 waits for the last wave.
    # Version 28 ends orders whose route closed and corrects the rules listed
    # in OrderRules. Strategy 15 explores by air and keeps the siege deadline.
    MAX_ORDERS=16_384
    MAX_TICKS=345_600
    CHUNK=480
    class Invalid < StandardError; end
    class ControlledSeat < Seat
      include LocalPracticeView
      prepend ParticipantObservation
      def initialize(match,seat,login)
        super(match.world,seat)
        @authority,@login=match,login
      end
      def order(kind,ids,target=nil)
        wire_ids=Match.wire_ids(kind,ids,target)
        return :selection unless wire_ids
        @authority.receive(@login,{'n'=>summary[:sequence]+1,'cmd'=>kind.to_s,'ids'=>wire_ids,'target'=>target}).last.to_sym
      end
    end

    attr_reader :world,:mode
    attr_writer :table_paused
    def initialize(match_id:,layout:,seed:,accounts:,owner:,teams:nil,bots:{},spectators:false,speed:1,time_pressure:0)
      raise Invalid,'invalid match identifier' unless match_id.is_a?(String) && match_id.bytesize.between?(1,96)
      raise Invalid,'invalid table roster' unless accounts.is_a?(Array) && accounts.size.between?(1,GameRoomTableControl::MAX_SEATS)
      @names=accounts.map { |n| n.dup.freeze }.freeze
      @owner=owner.dup.freeze
      raise Invalid,'invalid computer seats' unless bots.all? { |seat,level| seat.is_a?(Integer) &&
        seat.between?(0,@names.length-1) && Commander::INTERVAL.key?(level) }
      @params=[match_id.dup.freeze,layout.to_s,seed,@names.map(&:downcase),teams&.dup&.freeze,
        bots.sort.map { |s,d| [s,d.to_s] }]
      @params<<true if spectators==true
      @params<<['time_pressure',time_pressure] unless time_pressure.zero?
      @params.freeze
      @world=World.new(**Scenarios.skirmish(layout,@names.size,seed:seed,speed:speed),teams:teams)
      @world.enable_time_pressure(time_pressure,speed)
      humans=(0...@names.size).to_a-bots.keys
      @game=Match.new(@world,@names,spectators:spectators,practice:humans.one? && !bots.empty? ? humans.first : nil)
      @seats=@names.map(&:downcase).each_with_index.to_h
      raise Invalid,'missing authority' if @owner.strip.empty?
      @mode,@history,@bytes=:running,[],0
      @journal_version=28
      @computer_digest=Digest::SHA256.new
      slots=Commander.planning_slots(bots.keys,seed)
      @commanders=bots.sort.to_h { |s,level| [s,Commander.new(seat(s),difficulty:level,seed:seed+s,slot:slots[s])] }
    end
    def seat(index); ControlledSeat.new(self,index,@names.fetch(index)); end
    def query(...); @game.query(...); end
    def order_receipt(sender,body)
      result=receive(sender,body)
      result+[@game.order_confirmation(sender,result.first)]
    end
    def view(...); @game.view(...); end
    def sound_frame(...); @game.sound_frame(...); end
    def practice_allowed?(...); @game.practice_allowed?(...); end
    def step
      return if @table_paused || @mode!=:running
      @commanders.each_value(&:update)
      @world.step
    end
    def receive(sender,msg)
      return [nil,'paused'] unless (@mode==:running && !@table_paused) || @replaying_computers
      seat=@seats[sender.to_s.downcase]
      return [nil,'spectator'] if seat.nil?
      return [nil,'invalid'] unless msg.is_a?(Hash)
      # Normalise trusted local symbol names and network strings identically.
      wire=JSON.generate(msg)
      return [nil,'invalid'] if wire.bytesize>1000
      body=JSON.parse(wire,max_nesting:8)
      before=@world.summary(seat)[:sequence]
      result=@game.receive(sender,body)
      if @history && @world.summary(seat)[:sequence]>before
        row=JSON.generate([@world.tick,seat,body,result.last])
        if @journal_version>=5 && @commanders.key?(seat)
          @computer_digest.update(row).update("\n")
          return result
        end
        if @replaying_computers
          unless @rows[@cursor]==[@world.tick,seat,body,result.last]
            raise Invalid,'computer order replay mismatch'
          end
          @cursor+=1
        end
        @bytes+=row.bytesize+1
        if @bytes>LIMIT-2048 || @history.size>=MAX_ORDERS
          @history=nil # never silently migrate a truncated history
        else
          @history<<row.freeze
        end
      end
      result
    rescue JSON::ParserError,JSON::GeneratorError
      [nil,'invalid']
    end
    # Past the journal limit the battle goes on, but only on this computer.
    def transferable?; !!@history && @world.tick<=MAX_TICKS; end
    def restore_percent; @end_tick.to_i.positive? ? [@world.tick*100/@end_tick,100].min : 100; end
    # A held battle may be offered again when table ownership moves on before
    # the first successor's receipt entered the durable log.
    def hold_for(successor,confirmed_owner:nil)
      raise Invalid,'no complete handover available' unless transferable?
      raise Invalid,'wrong successor' unless [:running,:holding].include?(@mode) && successor.is_a?(String) &&
        !successor.casecmp?(@owner) && (@seats.key?(successor.downcase) ||
          (confirmed_owner.is_a?(String) && !successor.empty? && successor.casecmp?(confirmed_owner)))
      @successor=successor.downcase.freeze
      @offered_digest=nil
      @mode=:holding
    end
    # Ownership came back while the durable log still names this referee. A
    # successor holding a copy cannot commit it: the log accepts a receipt
    # only from the confirmed table owner.
    def reclaim(confirmed_owner:)
      return self if @mode==:running && @owner.casecmp?(confirmed_owner)
      raise Invalid,'ownership already transferred' unless @mode==:holding && @owner.casecmp?(confirmed_owner)
      @successor=@offered_digest=nil
      @mode=:running
      self
    end
    def transfer(recipient:,confirmed_owner:)
      raise Invalid,'not the confirmed successor' unless @mode==:holding && recipient.is_a?(String) &&
        recipient.casecmp?(@successor) && recipient.casecmp?(confirmed_owner)
      head=[@journal_version,@params,@world.tick]
      head<<@computer_digest.hexdigest if @journal_version>=5
      head<<@world.opening_ticks if @journal_version>=17
      header=JSON.generate(head)
      bytes="["+header+",["+@history.join(',')+"]]"
      raise Invalid,'transfer too large' if bytes.bytesize>LIMIT
      @offered_digest=Digest::SHA256.hexdigest(bytes)
      Transfer.new(bytes.freeze,@offered_digest)
    end
    def acknowledge(sender:,digest:,confirmed_owner:)
      unless @mode==:holding && sender.is_a?(String) && sender.casecmp?(@successor) &&
          sender.casecmp?(confirmed_owner) && @offered_digest && @offered_digest==digest
        raise Invalid,'unconfirmed handover'
      end
      @mode=:retired
      @history=@offered_digest=nil
    end

    class Transfer
      attr_reader :digest,:parts
      def initialize(bytes,digest)
        @bytes,@digest=bytes,digest
        @parts=(bytes.bytesize+CHUNK-1)/CHUNK
      end
      def part(n)
        raise Invalid,'unknown part' unless n.is_a?(Integer) && n.between?(0,@parts-1)
        {'hash'=>@digest,'i'=>n,'total'=>@parts,'body'=>Base64.strict_encode64(@bytes.byteslice(n*CHUNK,CHUNK))}
      end
    end

    class Receiver
      def digest; @digest if @complete; end
      def initialize(old_owner:,viewer:)
        @old,@viewer,@bytes,@taken=old_owner,viewer,+''.b,0
        raise Invalid,'identical owners' if @old.casecmp?(@viewer)
      end
      def accept(sender:,confirmed_owner:,packet:)
        raise Invalid,'wrong sender or owner' unless sender.is_a?(String) && @old.casecmp?(sender) && @viewer.casecmp?(confirmed_owner)
        raise Invalid,'invalid chunk' unless packet.is_a?(Hash)
        digest,i,total,body=packet.values_at('hash','i','total','body')
        raise Invalid,'invalid header' unless digest.is_a?(String) && /\A[a-f0-9]{64}\z/.match?(digest) &&
          total.is_a?(Integer) && total.between?(1,(LIMIT+CHUNK-1)/CHUNK) && i.is_a?(Integer) && i.between?(0,total-1) &&
          body.is_a?(String) && body.bytesize<=4*((CHUNK+2)/3)
        raise Invalid,'different stream' if @digest && (@digest!=digest || @total!=total)
        @digest,@total=digest,total
        return :duplicate if i<@taken
        return :gap unless i==@taken
        fragment=Base64.strict_decode64(body)
        raise Invalid,'wrong chunk size' unless fragment.bytesize.between?(1,CHUNK) &&
          (i==total-1 || fragment.bytesize==CHUNK) && @bytes.bytesize+fragment.bytesize<=LIMIT
        @bytes << fragment
        @taken+=1
        return :more unless @taken==total
        raise Invalid,'damaged transfer' unless Digest::SHA256.hexdigest(@bytes)==@digest
        @complete=true
        :complete
      rescue ArgumentError
        raise Invalid,'invalid chunk contents'
      end
      def journal_seed
        head=JSON.parse(@bytes,max_nesting:12).first
        seed=head[1][2] if head.is_a?(Array) && head[1].is_a?(Array)
        raise Invalid,'invalid journal' unless seed.is_a?(Integer) && seed.between?(0,0x7fff_ffff)
        seed
      rescue JSON::ParserError,NoMethodError
        raise Invalid,'invalid journal'
      end
      def recover(confirmed_owner:,**config)
        raise Invalid,'transfer incomplete or not owned' unless @complete && @viewer.casecmp?(confirmed_owner)
        # Only the first host knows the board seed. A successor takes it
        # from the journal it was handed, never from public table data.
        target=HostedMatch.new(**config,seed:journal_seed,owner:@viewer)
        target.send(:prepare_restore,@bytes)
        target
      end
    end

    # Incremental replay: at most the requested number of simulation steps
    # AND commands in a frame, even if every command has the same timestamp.
    def restore_step(budget:16)
      raise Invalid,'not restoring' unless @mode==:restoring && budget.is_a?(Integer) && budget.between?(1,256)
      budget.times do
        row=@rows[@cursor]
        if row && row.first==world.tick && !@commanders.key?(row[1])
          at,seat,body,result=row
          unless @game.receive(@names.fetch(seat),body)==[body['n'],result] && @world.summary(seat)[:sequence]==body['n']
            raise Invalid,'order replay mismatch'
          end
          @history << JSON.generate([at,seat,body,result]).freeze
          @bytes+=@history.last.bytesize+1
          @cursor+=1
        elsif world.tick<@end_tick && world.outcome.nil?
          # Run the same planners at the same ticks, including decisions
          # which produced no order. This reconstructs their scouting memory,
          # random stream and next decision time without sending object dumps.
          begin
            @replaying_computers=true
            @commanders.each_value(&:update)
          ensure
            @replaying_computers=false
          end
          raise Invalid,'missing computer order' if @journal_version==4 && @rows[@cursor]&.first==world.tick
          world.step
        elsif !row && world.tick==@end_tick
          raise Invalid,'computer order replay mismatch' if @journal_version>=5 && @computer_digest.hexdigest!=@expected_computer_digest
          @rows=nil
          @names.each_index { |s| world.take_activity(s);world.take_events(s) }
          @mode=:running
          return true
        else
          raise Invalid,'inconsistent replay time'
        end
      end
      false
    end
    private
    def prepare_restore(bytes)
      doc=JSON.parse(bytes,max_nesting:12)
      raise Invalid,'invalid journal' unless doc.is_a?(Array) && doc.size==2
      head,rows=doc
      valid_header=head.is_a?(Array) && head.first.is_a?(Integer) && case head.first
      when 4 then head.size==3
      when 5..22,24..28
        shape=head.first>=17 ? head.size==5 && head[4].eql?(@world.opening_ticks) : head.size==4
        shape && head[3].is_a?(String) && /\A[a-f0-9]{64}\z/.match?(head[3])
      else false
      end
      raise Invalid,'different match' unless valid_header && head[1]==@params &&
        head[2].is_a?(Integer) && head[2].between?(0,MAX_TICKS) && rows.is_a?(Array) && rows.size<=MAX_ORDERS
      @journal_version=head.first
      @world.legacy_order_rules! if @journal_version<28
      @world.legacy_landings! if @journal_version<27
      @world.legacy_coastal_rules! if @journal_version<26
      @world.legacy_submarine_rules! if @journal_version<25
      @world.legacy_surrender_rules! if @journal_version<24
      @world.legacy_air_sight! if @journal_version<21
      @world.legacy_march! if @journal_version<20
      @world.legacy_opening! if @journal_version<17
      @world.legacy_survival_rules! if @journal_version<16
      @world.legacy_strategy_rules! if @journal_version<13
      @world.legacy_repair_resumption! if @journal_version<12
      @world.legacy_magic_rules! if @journal_version<9
      @world.legacy_gathering_rules! if @journal_version<8
      @world.legacy_worker_rules! if @journal_version<7
      strategy=case @journal_version
      when 28 then 15
      when 27 then 14
      when 24..26 then 13
      when 22 then 12
      when 21 then 11
      when 19..20 then 10
      when 18 then 9
      when 15..17 then 8
      when 10..14 then @journal_version-7
      when 6..9 then 2
      else 1
      end
      slots=Commander.planning_slots(@params[5].map(&:first),@params[2])
      @commanders=@params[5].to_h { |seat,level| [seat,Commander.new(self.seat(seat),difficulty:level.to_sym,seed:@params[2]+seat,strategy:strategy,slot:slots[seat])] }
      @expected_computer_digest=head[3]
      prior=-1
      seq=Array.new(@names.size,0)
      rows.each do |row|
        raise Invalid,'bad row' unless row.is_a?(Array) && row.size==4
        at,seat,body,result=row
        raise Invalid,'bad row' unless at.is_a?(Integer) && at.between?(prior,head[2]) && at>=0 &&
          seat.is_a?(Integer) && seat.between?(0,@names.size-1) && body.is_a?(Hash) &&
          body['n']==seq[seat]+1 && body['n'].is_a?(Integer) && result.is_a?(String) && result.bytesize<32
        raise Invalid,'computer row in compact journal' if @journal_version>=5 && @commanders.key?(seat)
        prior=at
        seq[seat]+=1
      end
      @end_tick,@rows,@cursor,@mode=head[2],rows,0,:restoring
    rescue JSON::ParserError
      raise Invalid,'invalid journal'
    end
  end
end
