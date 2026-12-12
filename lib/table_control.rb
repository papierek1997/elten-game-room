require "json"
require "digest"
require_relative "game_participants"
require_relative "game_session_clock"

# A control record is not authoritative merely because it says "owner".
# Its digest must be anchored in the native session's owner-only discovery
# metadata. Stack authors are supplied by LiveSessions, never by the packet.
# This also permits a late joiner to verify historical controllers after the
# original owner has left, without granting that owner current permissions.
class GameRoomTableControl
  KIND = "table_control".freeze
  ANCHOR_KEY = "control_anchor".freeze
  MAX_SEATS = 8

  def self.canonical(value)
    case value
    when Hash
      value.keys.sort.each_with_object({}) { |key, copy| copy[key] = canonical(value[key]) }
    when Array then value.map { |item| canonical(item) }
    else value
    end
  end

  def self.anchor(record)
    { "seq" => record.sequence, "digest" => Digest::SHA256.hexdigest(JSON.generate(canonical(
      "sequence" => record.sequence, "sender" => record.sender, "packet" => record.packet))) }
  end

  def self.valid_anchor?(value)
    value.is_a?(Hash) && value.keys.sort == %w[digest seq] &&
      value["seq"].is_a?(Integer) && value["seq"].positive? &&
      value["digest"].is_a?(String) && /\A[0-9a-f]{64}\z/.match?(value["digest"])
  end

  def self.valid_data?(data, sequence:, sender:)
    return false unless data.is_a?(Hash) && (data.keys - %w[previous owner session_id controllers players from]).empty?
    return false unless GameRoomParticipants.same?(data["owner"], sender) && !sender.to_s.empty?
    return false unless data["session_id"].is_a?(Integer) && data["session_id"] >= 0
    return false unless data["from"].is_a?(Integer) && data["from"] >= 0 && data["from"] <= sequence
    previous = data["previous"]
    return false unless previous == nil || (valid_anchor?(previous) && previous["seq"] < sequence && [0, sequence].include?(data["from"]))
    return false if data.key?('players') && !self.valid_players?(data['players'])
    seats = data["controllers"]
    seats.is_a?(Hash) && seats.size <= MAX_SEATS && seats.all? do |seat, kind|
      seat.is_a?(String) && !seat.empty? && seat.length <= 64 && %w[human bot].include?(kind)
    end
  end

  def self.valid_players?(players)
    players.is_a?(Array) && players.size.between?(1, MAX_SEATS) &&
      players.all? { |player| player.is_a?(String) && player.length.between?(1, 64) } &&
      GameRoomParticipants.unique(players).size == players.size
  end

  def self.valid_archived_change?(event)
    event.is_a?(Hash) && (event.keys - %w[id players game_time]).empty? &&
      event['id'].is_a?(Integer) && event['id'].positive? && valid_players?(event['players']) &&
      (!event.key?('game_time') || GameRoomSessionClock.valid_event_time?(event['game_time']))
  end

  def players(session_id, initial:, before: Float::INFINITY)
    records = @rosters&.dig(session_id.to_i, initial.length)
    return initial.dup unless records
    record = last_before(records, before)
    record ? record.packet['data']['players'].dup : initial.dup
  end

  def replacements(session_id, initial:, before: Float::INFINITY)
    return [] unless @complete
    roster = initial
    @records.select do |record|
      data = record.packet['data']
      next false unless record.sequence < before && data['session_id'] == session_id.to_i && data['players']
      next false unless data['players'].length == initial.length
      changed = roster != data['players']
      roster = data['players']
      changed
    end
  end

  attr_reader :anchor, :records, :complete

  def initialize(founder:, records:, anchor:)
    @founder, @anchor, @records = founder.to_s, anchor, []
    @record_epochs = {}
    @complete = anchor == nil
    return if anchor == nil
    indexed = records.each_with_object({}) { |r, all| all[r.sequence] = r if r.packet["kind"] == KIND }
    cursor = anchor
    while self.class.valid_anchor?(cursor)
      record = indexed[cursor["seq"]]
      return unless record && self.class.anchor(record) == cursor
      @record_epochs[record.sequence] = cursor['digest'] if record.packet.frozen?
      data = record.packet["data"]
      return unless self.class.valid_data?(data, sequence: record.sequence, sender: record.sender)
      @records.unshift(record)
      cursor = data["previous"]
      if cursor == nil
        @complete = true
        index_rosters
        return
      end
    end
  end

  # Only the authenticated chain, in server order. A roster of another
  # length is ignored by replacements too. Unconfirmed prefixes have no index.
  private def index_rosters
    @records.each do |record|
      data = record.packet['data']
      next unless data['players']
      @rosters ||= {}
      by_size = (@rosters[data['session_id']] ||= {})
      (by_size[data['players'].length] ||= []) << record
    end
  end

  private def last_before(records, position)
    return records.last if records.empty? || records.last.sequence < position
    index = records.bsearch_index { |record| record.sequence >= position }
    records[index - 1] if index.positive?
  end

  def owner_at(sequence)
    return nil unless @complete
    return @founder if @records.empty?
    # Ownership starts at the entry itself. Only a root checkpoint can
    # additionally cover the prefix before that entry (see valid_data?).
    record = last_before(@records, sequence + 1)
    return record.packet['data']['owner'] if record
    root = @records.first.packet['data']
    root['from'].positive? && root['from'] <= sequence ? root['owner'] : @founder
  end

  def controllers(session_id, before: Float::INFINITY)
    return {} unless @complete
    @records.reverse_each do |record|
      next unless record.sequence < before
      data = record.packet["data"]
      return data["controllers"].dup if data["session_id"] == session_id.to_i
    end
    {}
  end

  def epoch
    @anchor ? @anchor["digest"] : "initial"
  end

  def epoch_at(sequence)
    record = last_before(@records, sequence)
    return 'initial' unless record
    @record_epochs[record.sequence] || self.class.anchor(record)['digest']
  end

  def current_owner
    owner_at(Float::INFINITY)
  end

  def authoritative_record?(record)
    @complete && @records.bsearch { |entry| entry.sequence >= record.sequence } == record
  end
end
