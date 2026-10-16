require 'base64'
require_relative 'progression'
require_relative '../game_participants'

module GameRoomDeathmatch
  # Reward evidence travels with the accepted kill. A new host or a returning
  # player derives the same rows without reusing today's roster or levels.
  module RewardEvent
    MAX_LENGTH = 64
    EPOCH = Date.new(2020, 1, 1)
    module_function

    def encode(kill, receipt = nil)
      value = "#{kill.fetch(:id)}:#{kill.fetch(:killer)}:#{kill.fetch(:victim)}"
      if receipt
        levels = receipt.fetch('levels')
        flags = receipt.fetch('active')
        helpers = receipt.fetch('assists')
        raise ArgumentError, 'Invalid Deathmatch reward receipt' unless levels.is_a?(Array) && levels.length.between?(2, 8) &&
          levels.all? { |level| level.is_a?(Integer) && level.between?(1, 65_535) } &&
          flags.is_a?(Array) && flags.length == levels.length && flags.all? { |flag| flag == true || flag == false } &&
          helpers.is_a?(Array) && helpers.uniq == helpers && helpers.all? { |seat| seat.is_a?(Integer) && seat.between?(0, levels.length - 1) } &&
          [true, false].include?(receipt['private']) && Date.iso8601(receipt.fetch('day')) >= EPOCH
        active = receipt.fetch('active').each_index.sum { |seat| receipt['active'][seat] ? 1 << seat : 0 }
        assists = receipt.fetch('assists').sum { |seat| 1 << seat }
        bytes = [1, (Date.iso8601(receipt.fetch('day')) - EPOCH).to_i, receipt['private'] ? 1 : 0,
          active, assists, levels.length, *levels].pack('C N C C C C n*')
        value += '|' + Base64.urlsafe_encode64(bytes, padding: false)
      end
      raise ArgumentError, 'Invalid Deathmatch reward event' unless decode(value)
      value
    end

    def decode(value)
      return unless value.is_a?(String) && value.bytesize <= MAX_LENGTH
      match = /\A([1-9][0-9]{0,9}):([0-7]):([0-7])(?:\|([A-Za-z0-9_-]+))?\z/.match(value)
      return unless match && match[2] != match[3]
      if match[4]
        bytes = Base64.urlsafe_decode64(match[4])
        return if bytes.bytesize < 13
        version, day, private_room, active, assists, count, *levels = bytes.unpack('C N C C C C n*')
        return unless version == 1 && count.between?(2, 8) && bytes.bytesize == 9 + count * 2 &&
          day <= (Date.new(9999, 12, 31) - EPOCH).to_i && [0, 1].include?(private_room) &&
          active < 1 << count && assists < 1 << count && levels.all? { |level| level.between?(1, 65_535) }
        active = count.times.map { |seat| active[seat] == 1 }
        assistants = count.times.select { |seat| assists[seat] == 1 }
        return unless [match[2].to_i, match[3].to_i].all? { |seat| active[seat] }
        return unless assistants.all? { |seat| active[seat] && ![match[2].to_i, match[3].to_i].include?(seat) }
        receipt = {'day' => (EPOCH + day).iso8601, 'private' => private_room == 1,
          'active' => active, 'levels' => levels, 'assists' => assistants}
      end
      [match[1].to_i, match[2].to_i, match[3].to_i, receipt]
    rescue ArgumentError
      nil
    end

    def valid_for?(decoded, players, active, teams = nil)
      return false unless decoded && decoded[1..2].all? { |seat| seat < players.length }
      _, _, victim, receipt = decoded
      return true unless receipt
      receipt['active'] == (active || Array.new(players.length, true)) && receipt['assists'].all? do |seat|
        !teams || teams[seat] != teams[victim]
      end
    end

    def rows(match, value, players:)
      decoded = decode(value)
      return [] unless decoded && decoded[3]
      sequence, killer, victim, receipt = decoded
      players = players.each_index.map { |seat| players[seat].downcase if receipt['active'][seat] }
      levels = receipt['levels']
      bots = players.compact.any? { |name| GameRoomParticipants.bot?(name) }
      humans = players.compact.count { |name| !GameRoomParticipants.bot?(name) }
      return [] if bots || humans < 2
      ([killer] + receipt['assists']).uniq.map do |seat|
        kind = seat == killer ? 'kill' : 'assist'
        base = Progression.kill_xp(levels[seat], levels[victim]) * Progression::SCALE
        base /= 4 if kind == 'assist'
        {'event_key' => Progression.event_key(match, "kill:#{sequence}", players[seat], kind),
          'account' => players[seat], 'day' => receipt['day'], 'season' => Progression.season(receipt['day']), 'kind' => kind,
          'payload' => JSON.generate(base: base, private: receipt['private'], bots: false, humans: humans, victim: players[victim])}
      end
    end
  end
end
