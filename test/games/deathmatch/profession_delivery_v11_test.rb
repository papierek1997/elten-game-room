require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_effect_delivery'

module ProfessionDeliveryTest
  class WithCombat < GameRoomDeathmatch::Engine
    def initialize(**options)
      super
      configure_professions(Array.new(8, 'soldier'))
    end
  end

  class WithoutCombat < WithCombat
    def snapshot
      super.reject { |key, _| %w[c a].include?(key) }
    end
  end

  [[0, 2, 5, 6, 7, 8, 10, 11], Array.new(8, 7), Array.new(8, 0)].each do |weapons|
    baseline = DeathmatchEffectDelivery.run(WithoutCombat, weapons: weapons, seconds: 30)
    candidate = DeathmatchEffectDelivery.run(WithCombat, weapons: weapons, seconds: 30)
    %w[generated snapshot wire].each do |stage|
      primary = ->(result) { result.fetch(stage).reject { |kind, _| kind == 'ricochet' } }
      assert(primary.call(candidate) == primary.call(baseline), "Combat data displaced #{stage} effects: #{JSON.generate(candidate)} != #{JSON.generate(baseline)}")
    end
    assert(candidate['wire_trace'] == baseline['wire_trace'], 'Combat data changed primary effects or player state per packet')
    puts "PASS eight-seat 30-second combat delivery at 50 ms #{weapons.inspect}: #{JSON.generate(candidate)}"
  end
end
