require_relative '../../support/game_option_editor_native'
require_relative '../../../lib/mania_pisania/practice'
require_relative '../../../lib/mania_pisania/braille'
NativeOptionTest.language = 'en'

now = 0.0
make = ->(mode, **more) { GameRoomTyping::Practice.new(
  options:{'variant'=>mode, 'input'=>'keyboard', 'minutes'=>1}.merge(more),
  word_bank:->(*) { 'abc' }, seed:3, multiplayer:true, clock:-> { now }) }
failures = []
[59.99, 60.0, 60.1].each do |space|
  now = 0.0
  run = make.call('free')
  run.start
  now = 59.9
  run.input('a')
  now = space
  run.input(' ')
  expected = space < 60
  failures << "Space at #{space}" unless run.finished? == !expected && run.completed_writing.nil? &&
    run.engine.correct_words == (expected ? 1 : 0)
end
%w[words memory survival].each do |variant|
  now = 0.0
  run = make.call(variant)
  run.start
  run.prompt_finished
  now = run.engine.deadline - 1
  2.times do
    run.pause
    snapshot = JSON.parse(JSON.generate(run.snapshot))
    now += 60
    run = make.call(variant)
    run.restore(snapshot, paused:false)
  end
  run.prompt_finished
  failures << "second pause: #{variant}" unless run.engine.deadline == now + 1
end
seed = (0..100).find { |n| Digest::SHA256.digest("#{n}:0").getbyte(0).even? && Digest::SHA256.digest("#{n}:1").getbyte(0).odd? }
mixed = GameRoomTyping::Practice.new(options:{'variant'=>'free', 'input'=>'mixed'},
  word_bank:nil, seed:seed, multiplayer:false)
mixed.start
failures << 'initial keyboard mode' unless mixed.take_notices.dig(0, 1).to_s.include?('Keyboard.')
mixed.input('a')
mixed.input(' ')
failures << 'next braille mode' unless mixed.braille? && mixed.take_notices == [[:prompt, 'Braille.']]
translator = GameRoomTyping::LibLouis.allocate
translator.define_singleton_method(:table_path) { |_| 'no-dll-needed' }
begin
  translator.translate('a' * 4097)
  failures << 'oversized word was accepted'
rescue GameRoomTyping::BrailleUnavailable
  # Already handled by both input and help commands.
rescue ArgumentError
  failures << 'bare exception escaped braille input'
end
raise failures.join(', ') unless failures.empty?
puts 'PASS Free typing deadline and repeated pause during prompts in all timed variants'
