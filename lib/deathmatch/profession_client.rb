module GameRoomDeathmatch
  module ProfessionClient
    private

    def profession_context
      return {} unless @replay&.state&.[](:professions)
      if @profession_request && (@side.nil? || @replay.state[:profession_entries][@side] != @profession_request[0] ||
          !@game.profession_value(@replay, @side, @profession_request[1]))
        @profession_request = nil
      end
      @profession_requests ||= {}
      @profession_requests[@side] ||= @profession_request if host? && @side && @profession_request
      @profession_requests.delete_if do |seat, (token, profession)|
        @replay.state[:profession_entries]&.[](seat) != token || !@game.profession_value(@replay, seat, profession)
      end
      seat, request = @profession_requests.first
      value = @game.profession_value(@replay, seat, request[1]) if request && profession_unlocked?(seat, request[1])
      {'deathmatch_profession' => host? ? value : nil}
    end

    def choose_profession(profession)
      return false if @closed || !@replay || @replay.finished? || @side.nil? || @control_ready == false
      value = @game.profession_value(@replay, @side, profession)
      return false unless value
      unless profession_unlocked?(@side, profession)
        @surface.profession_locked(profession) if @surface.respond_to?(:profession_locked)
        return false
      end
      token = @replay.state[:profession_entries][@side]
      @profession_request = [token, profession]
      if host?
        @profession_requests ||= {}
        @profession_requests[@side] = [token, profession]
      else
        send_profession_request
      end
      true
    end

    def send_profession_request
      return unless @profession_request && @side && @replay
      token, profession = @profession_request
      unless @replay.state[:profession_entries][@side] == token && @game.profession_value(@replay, @side, profession)
        @profession_request = nil
        return
      end
      return if @clock.call < @next_profession.to_f
      if emit_event('action' => 'profession', 'g' => @generation, 'r' => @roster, 'entry' => token, 'profession' => profession)
        @next_profession = @clock.call + 1.0
      end
    end

    def receive_profession(sender, packet)
      body = packet['d']
      seat = human_seat(sender)
      return false unless keys?(body, %w[action g r entry profession]) && body['action'] == 'profession' &&
        @control_ready != false && seat && body['g'] == @generation && body['r'] == @roster &&
        body['entry'] == @replay.state[:profession_entries][seat] && @game.profession_value(@replay, seat, body['profession'])
      return false unless profession_unlocked?(seat, body['profession'])
      name = sender.to_s.downcase
      return false unless packet['n'] > @event_sequences.fetch(name, -1)
      @event_sequences[name] = packet['n']
      @profession_requests ||= {}
      @profession_requests[seat] ||= [body['entry'], body['profession']]
      true
    end

    def valid_combat_state?(state)
      return false if @replay.state[:professions] && @replay.state[:professions].each_index.any? do |seat|
        @replay.state[:professions][seat].nil? && state['p'][seat][3] > 0
      end
      !state.key?('c') || valid_combat?(state['c'])
    end

    def valid_combat?(value)
      rows = CombatState.decode(value, @players.length)
      rows.each_with_index.all? do |row, seat|
        profession = row[0].zero? ? nil : Professions::IDS[row[0] - 1]
        profession == @replay.state[:professions]&.[](seat) &&
          row[5] <= @players.length && (row[5].zero? == row[6].zero?)
      end
    rescue ArgumentError
      false
    end

    def receive_combat(sender, packet, now)
      return unless sender.to_s.casecmp?(@owner) && member(sender) && packet_valid?(packet, 'state')
      body = packet['d']
      return unless keys?(body, %w[action g r combat]) && body['action'] == 'combat' &&
        sequence?(body['g']) && body['g'] >= @generation && body['r'] == @roster && valid_combat?(body['combat'])
      return unless packet['n'] > (@combat_sequence || -1)
      @combat_sequence = packet['n']
      @combat_state = body['combat'].dup.freeze
      @combat_generation, @combat_roster, @combat_epoch, @combat_at = body['g'], body['r'], @epoch, now
      merge_combat(now)
    end

    def merge_combat(now)
      return unless @snapshot && !host?
      valid = @combat_state && @combat_generation == @generation && @combat_roster == @roster &&
        @combat_epoch == @epoch && now >= @combat_at && now - @combat_at <= Client::STREAM_TIMEOUT && valid_combat?(@combat_state)
      if valid
        @snapshot = @snapshot.merge('c' => @combat_state) unless @snapshot['c'] == @combat_state
      elsif @snapshot.key?('c')
        @snapshot = @snapshot.reject { |key, _| key == 'c' }
      end
    end

    def clear_combat(reset_sequence: false)
      @combat_state = @combat_generation = @combat_roster = @combat_epoch = @combat_at = nil
      @combat_sequence = nil if reset_sequence
      @snapshot = @snapshot.reject { |key, _| key == 'c' } if !host? && @snapshot&.key?('c')
    end

    def send_combat
      return unless @snapshot.key?('c')
      if @sequence >= GameRoomRealtime::Protocol::MAX_SEQUENCE
        recover('DeathmatchSequenceExhausted')
        return
      end
      @sequence += 1
      body = {'action' => 'combat', 'g' => @generation, 'r' => @roster, 'combat' => @snapshot['c']}
      @channel.send(encode_packet(body, kind: 'state', sequence: @sequence))
    end
  end
end
