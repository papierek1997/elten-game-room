require_relative '../../support/game_option_editor_native'
require_relative '../../../lib/mania_pisania/practice'

# The time from a word's first character to its Space counts, including
# thinking after resume. Time before typing or actually paused never counts.
%i[own selected].product(%i[key space erased fresh], %i[local saved]).each do |source, boundary, path|
  t = 0.0
  build = lambda do
    GameRoomTyping::Practice.new(options: {'variant'=>'free', 'input'=>'keyboard', 'minutes'=>0},
      word_bank:nil, seed:3, multiplayer:false, clock:-> { t },
      text:(GameRoomTyping::Document.new('AB') if source == :selected))
  end
  p = build.call
  p.start
  t = 2.0
  p.input('A') unless boundary == :fresh
  p.input('B') if boundary == :space
  p.input("\b") if boundary == :erased
  2.times do
    p.pause
    data = JSON.parse(JSON.generate(p.snapshot))
    raise 'A new word was timed before typing' if boundary == :fresh && data['word_started']
    raise 'An erased word lost its start time' if boundary == :erased && !data['word_started']
    t += 60
    if path == :local
      p.resume
    else
      p = build.call
      p.restore(data, paused:false)
    end
  end
  t += 4
  p.input('A') if %i[erased fresh].include?(boundary)
  p.input('B') unless boundary == :space
  t += 1
  p.input(' ')
  p.finish unless p.finished?
  expected_ms = boundary == :fresh ? 1000 : 5000
  raise "#{[source, boundary, path]}: #{p.result.inspect}" unless
    p.result.values_at('words','errors','elapsed_ms','wpm') == [1,0,expected_ms,60_000.0/expected_ms]
end
puts 'PASS free typing: first key, erased and fresh words, final Space, repeated pauses and saved restores'
