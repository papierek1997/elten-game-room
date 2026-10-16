require_relative 'character_voices'

module GameRoomDeathmatch
  module CharacterVoiceClient
    VOICE_ROSTER_INTERVAL = 1.0

    private

    def voice_professions
      @replay.state[:professions] || Array.new(@players.length, 'soldier')
    end

    def voice_entry(seat)
      @replay.state[:profession_entries]&.[](seat) || 0
    end

    def voice_identity(seat)
      [@players[seat].to_s.downcase, voice_entry(seat), voice_professions[seat]]
    end

    def synchronize_character_voices
      return unless @replay && @players
      @voice_choices ||= {}
      @voice_choices.delete_if { |seat, value| seat >= @players.length || value.first != voice_identity(seat) }
      if host?
        profession = @side && voice_professions[@side]
        if profession
          id = (@voice_preferences || CharacterVoices.normalize(nil))[profession]
          @voice_choices[@side] = [voice_identity(@side), id]
        end
        update_voice_assignment
      end
      values = if host?
        @voice_rows.map(&:last)
      elsif @voice_roster && @voice_roster_boundary == [@epoch, @generation, @roster] && valid_voice_rows?(@voice_roster)
        @voice_roster.map(&:last)
      end
      @audio.character_voices = values if @audio.respond_to?(:character_voices=)
    end

    def update_voice_assignment
      signature = [@players, voice_professions, @replay.state[:profession_entries], @voice_choices]
      return if signature == @voice_assignment_signature
      @voice_assignment_signature = Marshal.load(Marshal.dump(signature))
      bots = @players.map { |name| bot_seat?(name) }
      choices = @voice_choices.transform_values(&:last)
      seed = Digest::SHA256.hexdigest([@base_match, @players, @replay.state[:profession_entries]].inspect).to_i(16)
      ids = CharacterVoices.assign(voice_professions, bots, choices, seed: seed)
      @voice_rows = ids.each_with_index.map { |id, seat| [voice_entry(seat), voice_professions[seat], id] }
    end

    def send_voice_preference
      return if host? || @side.nil? || !@epoch || @control_ready == false
      profession = voice_professions[@side]
      return unless profession
      id = (@voice_preferences || CharacterVoices.normalize(nil))[profession]
      return unless @voice_roster && @voice_roster_boundary == [@epoch, @generation, @roster] && valid_voice_rows?(@voice_roster)
      return if @voice_roster[@side].last == id
      signature = [@epoch, @generation, @roster, voice_identity(@side), id]
      return if signature == @voice_request_signature
      body = {'action' => 'voice', 'g' => @generation, 'r' => @roster,
        'entry' => voice_entry(@side), 'profession' => profession, 'voice' => id}
      @voice_request_signature = signature if emit_event(body)
    end

    def receive_voice_preference(sender, packet)
      body = packet['d']
      seat = human_seat(sender)
      return false unless @control_ready != false && seat && keys?(body, %w[action g r entry profession voice]) &&
        sequence?(body['g']) && body['g'] == @generation && body['r'] == @roster &&
        body['entry'].eql?(voice_entry(seat)) &&
        body['profession'] == voice_professions[seat] && body['profession'] &&
        CharacterVoices.valid?(body['profession'], body['voice'])
      name = sender.to_s.downcase
      return false unless packet['n'] > @event_sequences.fetch(name, -1)
      @event_sequences[name] = packet['n']
      @voice_choices ||= {}
      @voice_choices[seat] = [voice_identity(seat), body['voice']]
      true
    end

    def valid_voice_rows?(rows)
      rows.is_a?(Array) && rows.length == @players.length && rows.each_with_index.all? do |row, seat|
        row.is_a?(Array) && row.length == 3 && row[0].eql?(voice_entry(seat)) &&
          row[1] == voice_professions[seat] && CharacterVoices.valid?(row[1], row[2])
      end
    end

    def receive_voice_roster(sender, packet)
      return unless sender.to_s.casecmp?(@owner) && member(sender) && packet_valid?(packet, 'state')
      body = packet['d']
      return unless keys?(body, %w[action g r voices]) && body['action'] == 'voices' &&
        sequence?(body['g']) && body['g'] >= @generation && body['r'] == @roster && valid_voice_rows?(body['voices'])
      return unless packet['n'] > (@voice_roster_sequence || -1)
      @voice_roster_sequence = packet['n']
      @voice_roster = body['voices'].map { |row| row.dup.freeze }.freeze
      @voice_roster_boundary = [@epoch, body['g'], body['r']]
    end

    def send_voice_roster
      synchronize_character_voices
      signature = [@epoch, @generation, @roster, @voice_rows]
      now = @clock.call
      return if signature == @sent_voice_signature && now < @next_voice_roster.to_f
      if @sequence >= GameRoomRealtime::Protocol::MAX_SEQUENCE
        recover('DeathmatchSequenceExhausted')
        return
      end
      @sequence += 1
      body = {'action' => 'voices', 'g' => @generation, 'r' => @roster, 'voices' => @voice_rows}
      if @channel.send(encode_packet(body, kind: 'state', sequence: @sequence))
        @sent_voice_signature = signature
        # Cosmetic state still repeats to recover lost packets and reach late
        # observers; changed choices and connection boundaries send immediately.
        @next_voice_roster = now + VOICE_ROSTER_INTERVAL
      end
    end

    def clear_voice_roster(reset_sequence: false)
      @voice_roster = @voice_roster_boundary = nil
      @voice_request_signature = nil
      @sent_voice_signature = @next_voice_roster = nil
      @voice_roster_sequence = nil if reset_sequence
      @audio.character_voices = nil if @audio.respond_to?(:character_voices=)
    end
  end
end
