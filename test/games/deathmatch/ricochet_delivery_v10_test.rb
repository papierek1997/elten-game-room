require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_effect_delivery'

module RicochetDeliveryTest
  def self.assert(value, message)
    raise message unless value
  end

  class WithoutRicochets < GameRoomDeathmatch::Engine
    private

    def ricochet(_seat, _aim_offset); end
  end

  [[0, 1, 3, 7, 8, 10, 11, 12], Array.new(8, 3)].each do |weapons|
    baseline = DeathmatchEffectDelivery.run(WithoutRicochets, weapons: weapons)
    candidate = DeathmatchEffectDelivery.run(GameRoomDeathmatch::Engine, weapons: weapons)
    %w[generated snapshot wire].each do |stage|
      primary = candidate.fetch(stage).reject { |kind, _count| kind == 'ricochet' }
      assert(primary == baseline.fetch(stage), "Ricochets displaced existing #{stage} effects for #{weapons}: #{primary.inspect} != #{baseline.fetch(stage).inspect}")
    end
    %w[snapshot_trace wire_trace].each do |trace|
      assert(candidate[trace] == baseline[trace], "Ricochets changed the existing per-frame #{trace}, including effect IDs or mechanics")
    end
    assert(candidate['generated'].fetch('ricochet', 0) > 0, 'Pressure scenario has no ricochets')
    assert(candidate['max_primary_effects'] <= 12 && candidate['max_ricochet_effects'] <= 12, 'Effect storage is unbounded')
    puts "PASS eight-player 60-second delivery at 50 ms with #{weapons.inspect}: #{JSON.generate(candidate)}"
  end
end
