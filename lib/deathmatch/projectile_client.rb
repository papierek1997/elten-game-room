module GameRoomDeathmatch
  module ProjectileClient
    private

    def receive_arrows(sender, packet, now)
      return unless sender.to_s.casecmp?(@owner) && member(sender) && packet_valid?(packet, 'state')
      body = packet['d']
      return unless keys?(body, %w[action g r arrows]) && body['action'] == 'arrows' &&
        sequence?(body['g']) && body['g'] >= @generation && body['r'] == @roster && valid_arrows?(body['arrows'])
      return unless packet['n'] > (@arrow_sequence || -1)
      @arrow_sequence = packet['n']
      @arrow_state = body['arrows'].map(&:dup)
      @arrow_generation, @arrow_roster, @arrow_epoch, @arrow_at = body['g'], body['r'], @epoch, now
      merge_arrows(now)
    end

    def valid_arrows?(rows)
      return false unless @replay.state[:options]['deathmatch_professions'] == 1 && rows.is_a?(Array) && rows.length <= @players.length
      ids, seats = [], []
      rows.all? do |row|
        next false unless row.is_a?(Array) && row.length == 7
        id, seat, x, y, kind, eta, done = row
        valid = sequence?(id) && !ids.include?(id) && seat.is_a?(Integer) && seat.between?(0, @players.length - 1) &&
          !seats.include?(seat) && @replay.state[:professions][seat] == 'partisan' && @map.contains?(x, y) &&
          kind.is_a?(Integer) && [0, 1, 2].include?(kind) && finite?(eta, 0, 1.167) &&
          done.is_a?(Integer) && [0, 1].include?(done) && (done.zero? || eta.zero?)
        ids << id
        seats << seat
        valid
      end
    end

    def merge_arrows(now)
      return unless @snapshot && !host? && @replay.state[:options]['deathmatch_professions'] == 1
      valid = @arrow_state && @arrow_generation == @generation && @arrow_roster == @roster &&
        @arrow_epoch == @epoch && now >= @arrow_at && now - @arrow_at <= 0.3
      rows = valid ? @arrow_state : []
      @snapshot = @snapshot.merge('a' => rows) unless @snapshot['a'] == rows
    end

    def clear_arrows(reset_sequence: false)
      @arrow_state = @arrow_generation = @arrow_roster = @arrow_epoch = @arrow_at = nil
      @arrow_sequence = nil if reset_sequence
      @last_arrow_signature = nil
    end

    def send_arrows
      return unless @snapshot.key?('a')
      if @sequence >= GameRoomRealtime::Protocol::MAX_SEQUENCE
        recover('DeathmatchSequenceExhausted')
        return
      end
      @sequence += 1
      rows = @snapshot['a'].map { |row| row.map { |v| v.is_a?(Float) ? v.round(3) : v } }
      body = {'action' => 'arrows', 'g' => @generation, 'r' => @roster, 'arrows' => rows}
      @channel.send(encode_packet(body, kind: 'state', sequence: @sequence))
    end

    def urgent_arrow_state
      return unless host? && @snapshot
      signature = @snapshot.fetch('a', []).map { |row| [row[0], row[6]] }
      return if signature == @last_arrow_signature
      @last_arrow_signature = signature
      @next_send = 0.0
    end
  end
end
