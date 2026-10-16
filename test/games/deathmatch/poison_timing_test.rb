require_relative '../../../lib/deathmatch/engine'

def poisoned_engine(health: 100)
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  engine.configure_professions(%w[partisan soldier])
  engine.players[1].health = health
  engine.players[1].shield_left = 0
  engine.send(:apply_poison, 0, 1)
  engine
end

def check(value, message)
  raise message unless value
end

[[0.016], [0.017], [0.013, 0.047, 0.031, 0.009], [0.1], [0.023, 0.081, 0.007]].each do |steps|
  engine = poisoned_engine
  elapsed = 0.0
  index = 0
  while elapsed < 10.5
    dt = steps[index % steps.length]
    engine.step(dt)
    elapsed += dt
    index += 1
  end
  check(engine.players[1].health == 85, "Expected five ticks for #{steps.inspect}; got health #{engine.players[1].health}")
  check(engine.send(:combat, 1)[:poison].nil?, 'Poison did not expire')
  check(engine.players[0].kills.zero?, 'Poison without a death awarded a kill')
end

engine = poisoned_engine
engine.send(:advance_profession, 1, 1.999)
check(engine.players[1].health == 100, 'Early tick')
engine.send(:advance_profession, 1, 0.001)
check(engine.players[1].health == 97, 'Missing exact-boundary tick')
engine.send(:advance_profession, 1, 20.0)
check(engine.players[1].health == 85, 'Time beyond expiry dealt extra damage or lost ticks')

engine = poisoned_engine(health: 5)
engine.send(:advance_profession, 1, 10.0)
check(engine.drain_kills == [{id: 1, killer: 0, victim: 1}], 'Lethal poison must stop at one death')
check(engine.send(:combat, 1)[:poison].nil?, 'Death kept the poison active')

engine = poisoned_engine
engine.send(:advance_profession, 1, 1.9)
engine.send(:apply_poison, 0, 1)
engine.send(:advance_profession, 1, 0.2)
check(engine.players[1].health == 100, 'A new hit did not restart the timer')
engine.send(:clear_poison, 1, 'poison_end')
engine.send(:advance_profession, 1, 10.0)
check(engine.players[1].health == 100, 'Cured poison continued dealing damage')
puts 'PASS poison timing across irregular frames, expiry, lethal ticks, reset and cure'
