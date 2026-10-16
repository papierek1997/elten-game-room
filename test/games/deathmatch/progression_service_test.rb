require 'tmpdir'
require_relative '../../../lib/deathmatch/progression_service'

module DeathmatchProgressionServiceTest
  extend self
  P = GameRoomDeathmatch::Progression
  def assert(value, message)
    raise message unless value
  end
  def reward(id)
    {'event_key' => P.event_key('test', id, 'alice', 'kill'), 'account' => 'alice', 'day' => '2026-10-09',
      'season' => '2026-autumn', 'kind' => 'kill',
      'payload' => JSON.generate(base: 8 * P::SCALE, private: false, bots: false, humans: 2, victim: 'bob')}
  end
  class Work
    attr_reader :operation, :closed
    def busy?; !!(@operation || @result); end
    def start(&operation)
      return false if busy?
      @operation = operation
      true
    end
    def finish
      return unless @operation
      operation, @operation = @operation, nil
      @result = begin
        [operation.call, nil]
      rescue StandardError => e
        [nil, e]
      end
    end
    def take
      result, @result = @result, nil
      result
    end
    def close; @closed = true; end
  end
  class Store
    attr_accessor :failure
    attr_reader :rows, :calls
    def initialize; @rows, @calls = [], 0; end
    def publish(row)
      @calls += 1
      existing = @rows.find { |value| value['event_key'] == row['event_key'] }
      @rows << row.merge('__id' => @rows.size + 1) unless existing
      if @failure
        error, @failure = @failure, nil
        raise error
      end
      existing || @rows.last
    end
    def read(account, after:)
      @rows.select { |row| row['account'] == account && row['__id'] > after }
    end
  end
  Dir.mktmpdir('deathmatch-progression-') do |directory|
    paths = 0
    program = Object.new
    program.define_singleton_method(:data_path) { paths += 1; directory }
    work, store, now, valid = Work.new, Store.new, 0.0, true
    server_time = Time.utc(2026,10,9,12).to_i
    campaign_store = Object.new
    campaign_store.define_singleton_method(:read) { GameRoomDeathmatch::Campaign.new }
    outbox = GameRoomDeathmatch::ProgressionOutbox.new(program, account: 'alice', app_uuid: 'diagnostic')
    service = GameRoomDeathmatch::ProgressionService.new(program, account: 'alice', app_uuid: 'diagnostic',
      work: work, store: store, outbox: outbox, campaign_store: campaign_store, clock: -> { now },
      server_clock: -> { server_time }, valid: -> { valid })
    service.record([reward(1)])
    service.tick
    assert(paths.zero? && store.calls.zero?, 'UI callback performed file or network work')
    store.failure = GameRoomNetworkErrors::UncertainWrite.new('Response lost')
    work.finish
    service.tick
    assert(store.rows.length == 1 && service.last_error, 'Unknown write was discarded')
    # While network backoff is active, new rewards must reach the local outbox.
    service.record([reward(2)])
    work.finish
    service.tick
    work.finish
    service.tick
    assert(store.calls == 1, 'A new reward bypassed retry backoff')
    assert(outbox.merge([]).size == 2, 'Backoff lost durable pending rewards')
    now = 30
    service.tick
    work.finish
    service.tick
    assert(store.rows.size == 2 && service.profile('alice')[:total] == 16 * P::SCALE, 'Retry doubled or lost reward')
    assert(outbox.merge([]).empty?, 'Acknowledged rewards remain pending')
    assert(paths == 1, 'Repeated native data path resolution')
    service.request_campaign
    service.tick
    work.finish
    service.tick
    assert(service.campaign.is_a?(GameRoomDeathmatch::Campaign) && !service.campaign_error, 'Native worker did not publish campaign configuration')
    campaign_store.define_singleton_method(:read) { raise IOError, 'Diagnostic calendar unavailable' }
    service.request_campaign
    service.record([reward(3)])
    service.tick
    work.finish
    service.tick
    assert(service.profile('alice')[:total] == 24 * P::SCALE && !service.last_error,
      'Optional calendar failure blocked or discarded earned XP')
    assert(service.campaign_error && service.campaign.is_a?(GameRoomDeathmatch::Campaign),
      'Calendar failure was hidden or erased the last valid configuration')
    assert(outbox.merge([]).empty?, 'Calendar failure retained already acknowledged rewards')
    server_time = Time.utc(2026,12,1,12).to_i
    winter = service.profile('alice')
    assert(winter[:season] == '2026-winter' && winter[:seasonal][:progress].zero? &&
      winter[:total] == 24 * P::SCALE && winter[:season_totals][:'2026-autumn'] == 24 * P::SCALE,
      'A quiet season rollover lost main XP or reused the old seasonal progress')
    calls = store.calls
    10.times { now += 1; service.tick; work.finish }
    assert(store.calls == calls && !work.operation, 'Empty service polled the network')
    valid = false
    service.tick
    assert(work.closed, 'Changed account retained the managed worker')

    # A second instance sees the same persisted file and deduplicates pending work.
    outbox.merge([reward(4)])
    second = GameRoomDeathmatch::ProgressionOutbox.new(program, account: 'alice', app_uuid: 'diagnostic')
    assert(second.merge([reward(4)]).size == 1, 'Reload duplicated an outbox row')
    other = GameRoomDeathmatch::ProgressionOutbox.new(program, account: 'bob', app_uuid: 'diagnostic')
    assert(other.merge([]).empty?, 'Outbox crossed account boundary')
    failed = false
    begin
      second.merge([reward(4).merge('day' => '2026-10-10')])
    rescue IOError
      failed = true
    end
    assert(failed && second.merge([]).size == 1, 'Conflicting pending data overwritten')
  end
  puts 'PASS managed XP worker: nonblocking enqueue, retry backoff, durable outbox, deduplication, account guard, cached path, optional calendar failure and quiet season rollover'
end
